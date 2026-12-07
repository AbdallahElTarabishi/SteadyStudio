import SwiftUI
import Combine

/// Toggles and thresholds for the on-screen monitoring tools.
final class MonitoringSettings: ObservableObject {
    @Published var showGrid = false
    @Published var showHistogram = true
    @Published var focusPeaking = false
    @Published var zebra = false
    @Published var falseColor = false

    /// Zebra highlight threshold in luminance (0...1). Typical broadcast value ~0.9.
    @Published var zebraThreshold: CGFloat = 0.9

    /// True when at least one tool needs full-frame processing (not just an overlay).
    var needsProcessedFrames: Bool { focusPeaking || zebra || falseColor }

    /// True when any monitoring tool is active.
    var isAnyEnabled: Bool { showGrid || showHistogram || needsProcessedFrames }
}
