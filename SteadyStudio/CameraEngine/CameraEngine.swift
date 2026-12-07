import AVFoundation
import Combine
import ImageIO
import UIKit
import Photos

/// Errors thrown while configuring the capture pipeline.
enum CameraError: LocalizedError {
    case unauthorized
    case noDevice
    case cannotAddInput
    case cannotAddOutput
    case configurationFailed

    var errorDescription: String? {
        switch self {
        case .unauthorized:      return "Camera access is not authorized."
        case .noDevice:          return "No camera device is available."
        case .cannotAddInput:    return "Could not add the camera input."
        case .cannotAddOutput:   return "Could not add the capture output."
        case .configurationFailed: return "Camera configuration failed."
        }
    }
}

/// Core capture engine. Wraps an `AVCaptureSession` and exposes manual controls
/// (ISO, shutter, white balance, focus, zoom) plus photo/video capture.
///
/// This is the foundation of SteadyStudio. Higher-level modules (monitoring,
/// LUTs, gimbal control, tracking, creative modes) build on top of it.
final class CameraEngine: NSObject, ObservableObject {

    // MARK: - Published UI state

    @Published private(set) var isSessionRunning = false
    @Published private(set) var isRecording = false
    @Published private(set) var isAuthorized = false
    @Published private(set) var capabilitiesReady = false

    // MARK: - Manual controls (mirrored from the active device)

    @Published var iso: Float = 100
    @Published var shutterDuration: Double = 1.0 / 50.0
    @Published var whiteBalanceTemperature: Float = 5000
    @Published var focusPosition: Float = 0.5
    @Published var zoomFactor: CGFloat = 1.0

    // MARK: - Device capabilities

    @Published private(set) var minISO: Float = 20
    @Published private(set) var maxISO: Float = 100
    @Published private(set) var minZoom: CGFloat = 1.0
    @Published private(set) var maxZoom: CGFloat = 1.0

    // MARK: - Session

    let session = AVCaptureSession()
    private let sessionQueue = DispatchQueue(label: "com.steadystudio.session.queue")
    private let movieOutput = AVCaptureMovieFileOutput()
    private let photoOutput = AVCapturePhotoOutput()

    private var videoDeviceInput: AVCaptureDeviceInput?
    private var audioDeviceInput: AVCaptureDeviceInput?
    private var currentPosition: AVCaptureDevice.Position = .back
    private var isConfigured = false

    private(set) var lastRecordedURL: URL?

    // MARK: - Monitoring (peaking / zebra / false color / histogram)

    let monitoringSettings: MonitoringSettings
    let monitoring: MonitoringController

    var videoDevice: AVCaptureDevice? { videoDeviceInput?.device }

    // MARK: - Init

    override init() {
        let settings = MonitoringSettings()
        self.monitoringSettings = settings
        self.monitoring = MonitoringController(settings: settings)
        super.init()
    }

    /// Common shutter-speed presets exposed to the UI.
    static let shutterPresets: [Double] = [
        1.0 / 8000, 1.0 / 4000, 1.0 / 2000, 1.0 / 1000, 1.0 / 500,
        1.0 / 250, 1.0 / 125, 1.0 / 100, 1.0 / 60, 1.0 / 50,
        1.0 / 48, 1.0 / 30, 1.0 / 24
    ]

    static func formattedShutter(_ duration: Double) -> String {
        guard duration > 0 else { return "—" }
        return "1/\(Int((1.0 / duration).rounded()))"
    }

    // MARK: - Lifecycle

    /// Requests camera permission and configures the session once granted.
    func prepare() {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            DispatchQueue.main.async { self.isAuthorized = true }
            configureSessionIfNeeded()
            start()

        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { granted in
                DispatchQueue.main.async { self.isAuthorized = granted }
                guard granted else { return }
                self.configureSessionIfNeeded()
                self.start()
            }

        default:
            DispatchQueue.main.async { self.isAuthorized = false }
        }
    }

    func start() {
        sessionQueue.async {
            if !self.session.isRunning { self.session.startRunning() }
            let running = self.session.isRunning
            DispatchQueue.main.async { self.isSessionRunning = running }
        }
    }

    func stop() {
        sessionQueue.async {
            if self.session.isRunning { self.session.stopRunning() }
            let running = self.session.isRunning
            DispatchQueue.main.async { self.isSessionRunning = running }
        }
    }

    // MARK: - Session configuration

    private func configureSessionIfNeeded() {
        guard !isConfigured else { return }
        session.beginConfiguration()
        session.sessionPreset = .high

        guard let device = Self.bestDevice(for: currentPosition),
              let input = try? AVCaptureDeviceInput(device: device),
              session.canAddInput(input) else {
            session.commitConfiguration()
            return
        }
        session.addInput(input)
        videoDeviceInput = input

        if let audioDevice = AVCaptureDevice.default(for: .audio),
           let audioInput = try? AVCaptureDeviceInput(device: audioDevice),
           session.canAddInput(audioInput) {
            session.addInput(audioInput)
            audioDeviceInput = audioInput
        }

        if session.canAddOutput(movieOutput) { session.addOutput(movieOutput) }
        if session.canAddOutput(photoOutput) { session.addOutput(photoOutput) }

        monitoring.orientation = orientation(for: currentPosition)
        session.commitConfiguration()
        monitoring.attach(to: session)
        isConfigured = true
        refreshCapabilities()
    }

    private func orientation(for position: AVCaptureDevice.Position) -> CGImagePropertyOrientation {
        position == .front ? .leftMirrored : .right
    }

    private static func bestDevice(for position: AVCaptureDevice.Position) -> AVCaptureDevice? {
        let discovery = AVCaptureDevice.DiscoverySession(
            deviceTypes: [.builtInWideAngleCamera, .builtInUltraWideCamera, .builtInTelephotoCamera],
            mediaType: .video,
            position: position
        )
        return discovery.devices.first { $0.deviceType == .builtInWideAngleCamera }
            ?? discovery.devices.first
    }

    private func refreshCapabilities() {
        guard let device = videoDevice else { return }
        let format = device.activeFormat
        DispatchQueue.main.async {
            self.minISO = format.minISO
            self.maxISO = format.maxISO
            self.minZoom = 1.0
            self.maxZoom = min(format.videoMaxZoomFactor, 10.0)
            self.iso = device.iso
            self.zoomFactor = device.videoZoomFactor
            self.focusPosition = device.lensPosition
            self.whiteBalanceTemperature =
                device.temperatureAndTintValues(for: device.deviceWhiteBalanceGains).temperature
            self.capabilitiesReady = true
        }
    }

    // MARK: - Camera switching

    func switchCamera() {
        let newPosition: AVCaptureDevice.Position = (currentPosition == .back) ? .front : .back
        sessionQueue.async {
            guard let newDevice = Self.bestDevice(for: newPosition),
                  let newInput = try? AVCaptureDeviceInput(device: newDevice) else { return }

            self.session.beginConfiguration()
            if let current = self.videoDeviceInput { self.session.removeInput(current) }

            if self.session.canAddInput(newInput) {
                self.session.addInput(newInput)
                self.videoDeviceInput = newInput
                self.currentPosition = newPosition
            } else if let current = self.videoDeviceInput {
                self.session.addInput(current)
            }
            self.session.commitConfiguration()
            self.monitoring.orientation = self.orientation(for: newPosition)
            self.refreshCapabilities()
        }
    }

    // MARK: - Manual controls

    func setISO(_ value: Float) {
        guard let device = videoDevice else { return }
        let clamped = min(max(value, device.activeFormat.minISO), device.activeFormat.maxISO)
        do {
            try device.lockForConfiguration()
            device.setExposureModeCustom(duration: device.exposureDuration,
                                         iso: clamped,
                                         completionHandler: nil)
            device.unlockForConfiguration()
            DispatchQueue.main.async { self.iso = clamped }
        } catch { }
    }

    func setShutter(_ duration: Double) {
        guard let device = videoDevice else { return }
        var cmTime = CMTime(seconds: duration, preferredTimescale: 1_000_000)
        if CMTimeCompare(cmTime, device.activeFormat.minExposureDuration) < 0 {
            cmTime = device.activeFormat.minExposureDuration
        }
        if CMTimeCompare(cmTime, device.activeFormat.maxExposureDuration) > 0 {
            cmTime = device.activeFormat.maxExposureDuration
        }
        do {
            try device.lockForConfiguration()
            device.setExposureModeCustom(duration: cmTime,
                                         iso: device.iso,
                                         completionHandler: nil)
            device.unlockForConfiguration()
            DispatchQueue.main.async { self.shutterDuration = cmTime.seconds }
        } catch { }
    }

    func setWhiteBalance(_ kelvin: Float) {
        guard let device = videoDevice else { return }
        let tempTint = AVCaptureDevice.WhiteBalanceTemperatureAndTintValues(temperature: kelvin, tint: 0)
        var gains = device.deviceWhiteBalanceGains(for: tempTint)
        let maxGain = device.maxWhiteBalanceGain
        gains.redGain = min(max(gains.redGain, 1), maxGain)
        gains.greenGain = min(max(gains.greenGain, 1), maxGain)
        gains.blueGain = min(max(gains.blueGain, 1), maxGain)
        do {
            try device.lockForConfiguration()
            device.setWhiteBalanceModeLocked(with: gains, completionHandler: nil)
            device.unlockForConfiguration()
            DispatchQueue.main.async { self.whiteBalanceTemperature = kelvin }
        } catch { }
    }

    func setFocus(_ position: Float) {
        guard let device = videoDevice, device.isFocusModeSupported(.locked) else { return }
        let clamped = min(max(position, 0), 1)
        do {
            try device.lockForConfiguration()
            device.setFocusModeLocked(lensPosition: clamped, completionHandler: nil)
            device.unlockForConfiguration()
            DispatchQueue.main.async { self.focusPosition = clamped }
        } catch { }
    }

    func setZoom(_ factor: CGFloat) {
        guard let device = videoDevice else { return }
        let maxFactor = min(device.activeFormat.videoMaxZoomFactor, 10)
        let clamped = min(max(factor, 1), maxFactor)
        do {
            try device.lockForConfiguration()
            device.videoZoomFactor = clamped
            device.unlockForConfiguration()
            DispatchQueue.main.async { self.zoomFactor = clamped }
        } catch { }
    }

    // MARK: - Capture

    func toggleRecording() {
        if movieOutput.isRecording {
            movieOutput.stopRecording()
            return
        }
        guard session.isRunning,
              let connection = movieOutput.connection(with: .video) else { return }

        if connection.isVideoOrientationSupported {
            connection.videoOrientation = .portrait
        }
        if connection.isVideoMirroringSupported, currentPosition == .front {
            connection.isVideoMirrored = true
        }

        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("steady_\(UUID().uuidString).mov")
        movieOutput.startRecording(to: url, recordingDelegate: self)
        DispatchQueue.main.async { self.isRecording = true }
    }

    func capturePhoto() {
        guard session.isRunning else { return }
        let settings = AVCapturePhotoSettings()
        photoOutput.capturePhoto(with: settings, delegate: self)
    }
}

// MARK: - AVCaptureFileOutputRecordingDelegate

extension CameraEngine: AVCaptureFileOutputRecordingDelegate {
    func fileOutput(_ output: AVCaptureFileOutput,
                    didFinishRecordingTo outputFileURL: URL,
                    from connections: [AVCaptureConnection],
                    error: Error?) {
        self.lastRecordedURL = outputFileURL
        DispatchQueue.main.async { self.isRecording = false }

        guard error == nil else { return }
        PHPhotoLibrary.requestAuthorization(for: .addOnly) { status in
            guard status == .authorized || status == .limited else { return }
            PHPhotoLibrary.shared().performChanges {
                PHAssetCreationRequest.forAsset()
                    .addResource(with: .video, fileURL: outputFileURL, options: nil)
            } completionHandler: { _, _ in }
        }
    }
}

// MARK: - AVCapturePhotoCaptureDelegate

extension CameraEngine: AVCapturePhotoCaptureDelegate {
    func photoOutput(_ output: AVCapturePhotoOutput,
                     didFinishProcessingPhoto photo: AVCapturePhoto,
                     error: Error?) {
        guard error == nil, let data = photo.fileDataRepresentation() else { return }
        PHPhotoLibrary.requestAuthorization(for: .addOnly) { status in
            guard status == .authorized || status == .limited else { return }
            PHPhotoLibrary.shared().performChanges {
                PHAssetCreationRequest.forAsset()
                    .addResource(with: .photo, data: data, options: nil)
            } completionHandler: { _, _ in }
        }
    }
}
