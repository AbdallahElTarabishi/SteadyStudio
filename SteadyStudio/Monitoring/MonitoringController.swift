import AVFoundation
import CoreImage
import Combine
import UIKit

/// Owns the `AVCaptureVideoDataOutput` used for monitoring and turns frames into a
/// processed `CGImage` (peaking/zebra/false color) plus a live histogram.
///
/// Frames are throttled so the preview stays smooth.
final class MonitoringController: NSObject, ObservableObject {

    @Published private(set) var processedImage: CGImage?
    @Published private(set) var histogram: [Float] = Array(repeating: 0, count: 64)

    let settings: MonitoringSettings

    /// Set by `CameraEngine` when the active camera changes so frames render upright.
    var orientation: CGImagePropertyOrientation = .right

    private let output = AVCaptureVideoDataOutput()
    private let processingQueue = DispatchQueue(label: "com.steadystudio.monitoring.queue")
    private let frameProcessor = FrameProcessor()
    private var frameIndex = 0

    init(settings: MonitoringSettings) {
        self.settings = settings
        super.init()
        output.videoSettings = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA
        ]
        output.alwaysDiscardsLateVideoFrames = true
        output.setSampleBufferDelegate(self, queue: processingQueue)
    }

    /// Adds the video data output to the given session (idempotent).
    func attach(to session: AVCaptureSession) {
        guard !session.outputs.contains(output), session.canAddOutput(output) else { return }
        session.addOutput(output)
    }
}

// MARK: - AVCaptureVideoDataOutputSampleBufferDelegate

extension MonitoringController: AVCaptureVideoDataOutputSampleBufferDelegate {
    func captureOutput(_ output: AVCaptureOutput,
                       didOutput sampleBuffer: CMSampleBuffer,
                       from connection: AVCaptureConnection) {
        guard settings.needsProcessedFrames else { return }

        // Throttle: process every other frame (~15fps at 30fps capture).
        frameIndex += 1
        if frameIndex % 2 != 0 { return }

        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        let source = CIImage(cvPixelBuffer: pixelBuffer)

        let image = frameProcessor.renderFrame(source, settings: settings, orientation: orientation)
        let bins = frameProcessor.histogram(of: source.oriented(orientation))

        DispatchQueue.main.async {
            self.processedImage = image
            self.histogram = bins
        }
    }
}
