import BoseKit

/// What the "cycle noise modes" shortcut switches to next.
public enum NoiseModeCycle {
    /// The mode after `current` in the headphones' order, wrapping around.
    /// With no current mode (custom settings), the first one.
    public static func next(after current: Int?, in modes: [NoiseModes.Mode]) -> NoiseModes.Mode? {
        guard !modes.isEmpty else { return nil }
        guard let current, let position = modes.firstIndex(where: { $0.index == current }) else { return modes[0] }
        return modes[(position + 1) % modes.count]
    }

    /// QC35-era noise cancelling: Off → Low → High → Off.
    public static func next(after level: ClassicNoiseCancelling.Level) -> ClassicNoiseCancelling.Level {
        switch level {
        case .off: .low
        case .low: .high
        case .high: .off
        }
    }
}

extension AppModel {
    /// Switches to the next noise mode. Returns what to show on screen.
    public func cycleNoiseMode() async -> String {
        guard isReady, let snapshot else { return "Not Connected" }
        if let state = snapshot[NoiseModes.self], let mode = NoiseModeCycle.next(after: state.current, in: state.modes) {
            await selectMode(mode.index)
            return mode.name
        }
        if let classic = snapshot[ClassicNoiseCancelling.self] {
            let level = NoiseModeCycle.next(after: classic.level)
            await setClassicNoiseCancelling(level)
            return "Noise Cancelling " + PanelText.classicLevel(level)
        }
        return "No Noise Modes"
    }
}
