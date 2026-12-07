import CoreImage
import UIKit

/// Applies professional monitoring looks to camera frames using built-in Core Image
/// filters (no custom kernels, so it stays portable and easy to verify):
///
/// - **Focus peaking**: highlights high-contrast edges.
/// - **Zebra**: tints pixels brighter than a luminance threshold.
/// - **False color**: maps luminance to an exposure color ramp.
/// - **Histogram**: 64-bin luminance distribution.
final class FrameProcessor {

    private let context = CIContext(options: [.useSoftwareRenderer: false])

    // MARK: - Public entry point

    /// Renders a processed `CGImage` for display from a raw camera pixel buffer image.
    func renderFrame(_ image: CIImage,
                     settings: MonitoringSettings,
                     orientation: CGImagePropertyOrientation) -> CGImage? {
        var ci = image.oriented(orientation)
        ci = process(ci, settings: settings)
        let extent = ci.extent.isInfinite ? image.extent : ci.extent
        guard !extent.isEmpty else { return nil }
        return context.createCGImage(ci, from: extent)
    }

    private func process(_ image: CIImage, settings: MonitoringSettings) -> CIImage {
        if settings.falseColor {
            return falseColor(image)
        }

        var result = image
        if settings.focusPeaking {
            result = peakingOverlay(image, color: CIColor(red: 1, green: 0.1, blue: 0.1))
                .composited(over: result)
        }
        if settings.zebra {
            result = zebraOverlay(image, threshold: settings.zebraThreshold)
                .composited(over: result)
        }
        return result
    }

    // MARK: - Focus peaking

    private func peakingOverlay(_ image: CIImage, color: CIColor) -> CIImage {
        let edges = image.applyingFilter("CIEdges", parameters: [kCIInputIntensityKey: 5.0])
        let boosted = edges.applyingFilter("CIColorControls", parameters: [
            kCIInputContrastKey: 4.0,
            kCIInputBrightnessKey: -0.35
        ])
        // Move the (grayscale) edge intensity into the alpha channel and paint it `color`.
        let matrix = CIFilter(name: "CIColorMatrix", parameters: [
            kCIInputImageKey: boosted,
            "inputRVector": CIVector(x: 0, y: 0, z: 0, w: 0),
            "inputGVector": CIVector(x: 0, y: 0, z: 0, w: 0),
            "inputBVector": CIVector(x: 0, y: 0, z: 0, w: 0),
            "inputAVector": CIVector(x: 0.333, y: 0.333, z: 0.333, w: 0),
            "inputBiasVector": CIVector(x: color.red, y: color.green, z: color.blue, w: 0)
        ])
        return matrix?.outputImage ?? CIImage.empty()
    }

    // MARK: - Zebra

    private func zebraOverlay(_ image: CIImage, threshold: CGFloat) -> CIImage {
        let gray = image.applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: 0.0])
        let mask = gray.applyingFilter("CIColorCurves", parameters: [
            "inputCurvesDomain": CIVector(x: 0, y: 1),
            "inputCurvesData": Self.stepCurveData(threshold: threshold)
        ])
        // Colorize the 0/1 mask into the zebra tint.
        return mask.applyingFilter("CIColorMatrix", parameters: [
            "inputRVector": CIVector(x: 0, y: 0, z: 0, w: 0),
            "inputGVector": CIVector(x: 0, y: 0, z: 0, w: 0),
            "inputBVector": CIVector(x: 0, y: 0, z: 0, w: 0),
            "inputAVector": CIVector(x: 0.333, y: 0.333, z: 0.333, w: 0),
            "inputBiasVector": CIVector(x: 1, y: 0.25, z: 0.25, w: 0)
        ])
    }

    private static func stepCurveData(threshold: CGFloat, samples: Int = 64) -> Data {
        var values: [Float] = []
        values.reserveCapacity(samples * 3)
        for i in 0..<samples {
            let x = CGFloat(i) / CGFloat(samples - 1)
            let value: Float = x < threshold ? 0 : 1
            values.append(value)
            values.append(value)
            values.append(value)
        }
        return values.withUnsafeBufferPointer { Data(buffer: $0) }
    }

    // MARK: - False color

    private struct ColorStop {
        let pos: CGFloat
        let r: CGFloat
        let g: CGFloat
        let b: CGFloat
    }

    private func falseColor(_ image: CIImage) -> CIImage {
        let gray = image.applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: 0.0])
        return gray.applyingFilter("CIColorCurves", parameters: [
            "inputCurvesDomain": CIVector(x: 0, y: 1),
            "inputCurvesData": Self.falseColorCurveData()
        ])
    }

    private static func falseColorCurveData(samples: Int = 96) -> Data {
        let stops: [ColorStop] = [
            ColorStop(pos: 0.00, r: 0.25, g: 0.00, b: 0.60), // shadows
            ColorStop(pos: 0.25, r: 0.00, g: 0.00, b: 1.00), // blue
            ColorStop(pos: 0.50, r: 0.00, g: 1.00, b: 0.00), // mid gray -> green
            ColorStop(pos: 0.70, r: 1.00, g: 1.00, b: 0.00), // yellow
            ColorStop(pos: 0.85, r: 1.00, g: 0.00, b: 0.00), // red (near clipping)
            ColorStop(pos: 1.00, r: 1.00, g: 1.00, b: 1.00)  // clipped -> white
        ]

        func ramp(_ x: CGFloat) -> (Float, Float, Float) {
            let clamped = min(max(x, 0), 1)
            for i in 0..<(stops.count - 1) {
                let a = stops[i], b = stops[i + 1]
                if clamped >= a.pos && clamped <= b.pos {
                    let span = max(b.pos - a.pos, 0.0001)
                    let t = (clamped - a.pos) / span
                    return (
                        Float(a.r + (b.r - a.r) * t),
                        Float(a.g + (b.g - a.g) * t),
                        Float(a.b + (b.b - a.b) * t)
                    )
                }
            }
            return (1, 1, 1)
        }

        var values: [Float] = []
        values.reserveCapacity(samples * 3)
        for i in 0..<samples {
            let x = CGFloat(i) / CGFloat(samples - 1)
            let (r, g, b) = ramp(x)
            values.append(r)
            values.append(g)
            values.append(b)
        }
        return values.withUnsafeBufferPointer { Data(buffer: $0) }
    }

    // MARK: - Histogram

    /// Returns a normalized (0...1) 64-bin luminance histogram.
    func histogram(of image: CIImage) -> [Float] {
        let binCount = 64
        let extent = image.extent
        guard !extent.isEmpty, !extent.isInfinite else {
            return Array(repeating: 0, count: binCount)
        }

        guard let filter = CIFilter(name: "CIAreaHistogram", parameters: [
            kCIInputImageKey: image,
            kCIInputExtentKey: CIVector(cgRect: extent),
            "inputCount": binCount,
            "inputScale": 1.0
        ]), let output = filter.outputImage else {
            return Array(repeating: 0, count: binCount)
        }

        let outExtent = output.extent
        let width = Int(outExtent.width)
        guard width > 0 else { return Array(repeating: 0, count: binCount) }

        var buffer = [Float](repeating: 0, count: width * 4)
        context.render(output,
                       toBitmap: &buffer,
                       rowBytes: width * 4 * MemoryLayout<Float>.size,
                       bounds: outExtent,
                       format: .RGBAf,
                       colorSpace: nil)

        var bins = [Float](repeating: 0, count: width)
        for i in 0..<width { bins[i] = max(0, buffer[i * 4]) }

        if let maxValue = bins.max(), maxValue > 0 {
            bins = bins.map { $0 / maxValue }
        }
        return bins
    }
}
