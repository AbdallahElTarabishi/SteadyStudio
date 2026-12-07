import SwiftUI
import UIKit

/// Main camera screen with a Blackmagic-style HUD:
/// live preview, monitoring overlays, manual controls, and capture controls.
struct CameraScreen: View {
    @StateObject private var engine = CameraEngine()
    @State private var showControls = true

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            if engine.isAuthorized {
                previewArea
                hud
            } else {
                PermissionView()
            }
        }
        .preferredColorScheme(.dark)
        .onAppear { engine.prepare() }
        .onDisappear { engine.stop() }
    }

    // MARK: - Preview + monitoring overlays

    private var previewArea: some View {
        ZStack {
            CameraPreviewView(session: engine.session)
                .ignoresSafeArea()

            VideoPreviewRenderView(image: engine.monitoring.processedImage)
                .ignoresSafeArea()
                .opacity(renderOverlayOpacity)

            if engine.monitoringSettings.showGrid {
                GridOverlay()
                    .ignoresSafeArea()
            }
        }
    }

    private var renderOverlayOpacity: Double {
        guard engine.monitoringSettings.needsProcessedFrames,
              engine.monitoring.processedImage != nil else { return 0 }
        return 1
    }

    // MARK: - HUD

    private var hud: some View {
        VStack(spacing: 0) {
            TopStatusBar(engine: engine, showControls: $showControls)

            if engine.monitoringSettings.showHistogram {
                HStack {
                    Spacer()
                    HistogramView(bins: engine.monitoring.histogram)
                }
                .padding(.top, 6)
            }

            Spacer()

            if showControls {
                ManualControlsPanel(engine: engine)
                    .padding(.bottom, 8)
                    .transition(.opacity)
            }

            BottomBar(engine: engine)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }
}

// MARK: - Permission

private struct PermissionView: View {
    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "camera.aperture")
                .font(.system(size: 52))
            Text("SteadyStudio")
                .font(.system(size: 22, weight: .bold, design: .monospaced))
            Text("Camera access is required to shoot.\nEnable it in Settings, then reopen the app.")
                .font(.footnote)
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
            Button("Open Settings") {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    UIApplication.shared.open(url)
                }
            }
            .buttonStyle(.borderedProminent)
        }
        .padding()
        .foregroundStyle(.white)
    }
}

// MARK: - Top status bar

private struct TopStatusBar: View {
    @ObservedObject var engine: CameraEngine
    @Binding var showControls: Bool

    var body: some View {
        HStack(spacing: 8) {
            chip(engine.isRecording ? "REC" : "STBY",
                 color: engine.isRecording ? .red : .green)
            chip("\(Int(engine.zoomFactor * 100))%", color: .white.opacity(0.85))

            Spacer()

            Button {
                withAnimation(.easeInOut(duration: 0.15)) { showControls.toggle() }
            } label: {
                Image(systemName: showControls ? "slider.horizontal.3" : "slider.horizontal.2.square")
                    .font(.system(size: 16, weight: .semibold))
                    .padding(9)
                    .background(.black.opacity(0.45), in: Circle())
                    .foregroundStyle(.white)
            }
        }
    }

    private func chip(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.system(size: 12, weight: .bold, design: .monospaced))
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(.black.opacity(0.45), in: Capsule())
            .foregroundStyle(color)
    }
}

// MARK: - Manual controls + monitoring toggles

private struct ManualControlsPanel: View {
    @ObservedObject var engine: CameraEngine

    var body: some View {
        VStack(spacing: 6) {
            MonitoringToggles(settings: engine.monitoringSettings)

            HUDControl(title: "ISO",
                       value: String(format: "%.0f", engine.iso),
                       valueBinding: Binding(
                        get: { Double(engine.iso) },
                        set: { engine.setISO(Float($0)) }),
                       range: Double(engine.minISO)...Double(max(engine.maxISO, engine.minISO + 1)))

            HUDControl(title: "WB",
                       value: "\(Int(engine.whiteBalanceTemperature))K",
                       valueBinding: Binding(
                        get: { Double(engine.whiteBalanceTemperature) },
                        set: { engine.setWhiteBalance(Float($0)) }),
                       range: 2000...8000)

            HUDControl(title: "FOCUS",
                       value: String(format: "%.2f", engine.focusPosition),
                       valueBinding: Binding(
                        get: { Double(engine.focusPosition) },
                        set: { engine.setFocus(Float($0)) }),
                       range: 0...1)

            HUDControl(title: "ZOOM",
                       value: String(format: "%.1fx", engine.zoomFactor),
                       valueBinding: Binding(
                        get: { Double(engine.zoomFactor) },
                        set: { engine.setZoom(CGFloat($0)) }),
                       range: Double(engine.minZoom)...Double(max(engine.maxZoom, engine.minZoom + 0.1)))

            ShutterChips(engine: engine)
        }
        .padding(10)
        .background(.black.opacity(0.4), in: RoundedRectangle(cornerRadius: 14))
    }
}

private struct MonitoringToggles: View {
    @ObservedObject var settings: MonitoringSettings

    var body: some View {
        HStack(spacing: 6) {
            toggle("GRID", isOn: $settings.showGrid)
            toggle("HIST", isOn: $settings.showHistogram)
            toggle("PEAK", isOn: $settings.focusPeaking)
            toggle("ZEBRA", isOn: $settings.zebra)
            toggle("FALSE", isOn: $settings.falseColor)
        }
    }

    private func toggle(_ title: String, isOn: Binding<Bool>) -> some View {
        Button {
            isOn.wrappedValue.toggle()
        } label: {
            Text(title)
                .font(.system(size: 10, weight: .bold, design: .monospaced))
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(isOn.wrappedValue ? Color.yellow : Color.white.opacity(0.12), in: Capsule())
                .foregroundStyle(isOn.wrappedValue ? .black : .white)
        }
    }
}

private struct HUDControl: View {
    let title: String
    let value: String
    let valueBinding: Binding<Double>
    let range: ClosedRange<Double>

    var body: some View {
        HStack(spacing: 8) {
            Text(title)
                .font(.system(size: 10, weight: .bold, design: .monospaced))
                .frame(width: 46, alignment: .leading)
                .foregroundStyle(.white.opacity(0.7))
            Slider(value: valueBinding, in: range)
                .tint(.yellow)
            Text(value)
                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                .frame(width: 52, alignment: .trailing)
                .foregroundStyle(.yellow)
        }
    }
}

private struct ShutterChips: View {
    @ObservedObject var engine: CameraEngine

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(CameraEngine.shutterPresets, id: \.self) { preset in
                    let selected = abs(preset - engine.shutterDuration) < 0.0001
                    Button {
                        engine.setShutter(preset)
                    } label: {
                        Text(CameraEngine.formattedShutter(preset))
                            .font(.system(size: 10, weight: .bold, design: .monospaced))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .background(selected ? Color.yellow : Color.white.opacity(0.12),
                                        in: Capsule())
                            .foregroundStyle(selected ? .black : .white)
                    }
                }
            }
            .padding(.top, 2)
        }
    }
}

// MARK: - Bottom capture bar

private struct BottomBar: View {
    @ObservedObject var engine: CameraEngine

    var body: some View {
        HStack {
            Button {
                engine.capturePhoto()
            } label: {
                Image(systemName: "camera")
                    .font(.system(size: 20, weight: .semibold))
                    .frame(width: 48, height: 48)
                    .background(.black.opacity(0.45), in: Circle())
                    .foregroundStyle(.white)
            }

            Spacer()

            Button {
                engine.toggleRecording()
            } label: {
                ZStack {
                    Circle().stroke(.white, lineWidth: 4).frame(width: 72, height: 72)
                    RoundedRectangle(cornerRadius: engine.isRecording ? 6 : 30)
                        .fill(.red)
                        .frame(width: engine.isRecording ? 30 : 58,
                               height: engine.isRecording ? 30 : 58)
                }
            }

            Spacer()

            Button {
                engine.switchCamera()
            } label: {
                Image(systemName: "arrow.triangle.2.circlepath.camera")
                    .font(.system(size: 20, weight: .semibold))
                    .frame(width: 48, height: 48)
                    .background(.black.opacity(0.45), in: Circle())
                    .foregroundStyle(.white)
            }
        }
        .padding(.top, 12)
    }
}

// MARK: - Grid + Histogram

private struct GridOverlay: View {
    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            Path { path in
                for i in 1..<3 {
                    let x = w * CGFloat(i) / 3
                    path.move(to: CGPoint(x: x, y: 0))
                    path.addLine(to: CGPoint(x: x, y: h))
                    let y = h * CGFloat(i) / 3
                    path.move(to: CGPoint(x: 0, y: y))
                    path.addLine(to: CGPoint(x: w, y: y))
                }
                path.move(to: CGPoint(x: w / 2, y: h / 2 - 14))
                path.addLine(to: CGPoint(x: w / 2, y: h / 2 + 14))
                path.move(to: CGPoint(x: w / 2 - 14, y: h / 2))
                path.addLine(to: CGPoint(x: w / 2 + 14, y: h / 2))
            }
            .stroke(Color.white.opacity(0.4), lineWidth: 0.75)
        }
        .allowsHitTesting(false)
    }
}

private struct HistogramView: View {
    let bins: [Float]

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            let count = bins.count
            Path { path in
                path.move(to: CGPoint(x: 0, y: h))
                for (index, value) in bins.enumerated() {
                    let x = count > 1 ? w * CGFloat(index) / CGFloat(count - 1) : 0
                    let clamped = CGFloat(max(0, min(1, value)))
                    path.addLine(to: CGPoint(x: x, y: h - h * clamped))
                }
                path.addLine(to: CGPoint(x: w, y: h))
                path.closeSubpath()
            }
            .fill(Color.green.opacity(0.6))
        }
        .frame(width: 120, height: 56)
        .background(Color.black.opacity(0.5))
        .overlay(Rectangle().stroke(Color.white.opacity(0.3), lineWidth: 0.5))
        .allowsHitTesting(false)
    }
}
