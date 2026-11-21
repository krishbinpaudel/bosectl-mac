/// Decides which features are re-read, and how often. Pure, so the rules
/// that keep Bluetooth traffic (and Mac wakeups) down are unit-tested.
///
/// - Nothing is read while nobody is looking.
/// - With the panel closed, only the battery is read, every five minutes,
///   and only if the menu bar shows it.
/// - With the panel open, each periodic feature runs at its own interval,
///   grouped so one timer serves every feature with the same interval.
public enum RefreshScheduler {
    /// Battery changes ~1% every few minutes; that's all a closed panel needs.
    public static let backgroundBatteryInterval: Duration = .seconds(300)

    public static func shouldRun(_ feature: FeatureID, watching: Bool, menuBarBattery: Bool) -> Bool {
        watching || (menuBarBattery && feature == Battery.id)
    }

    /// Interval → features to re-read on that timer, in the given order.
    public static func plan(_ features: [(FeatureID, RefreshPolicy)], watching: Bool,
                            menuBarBattery: Bool) -> [Duration: [FeatureID]] {
        var plan: [Duration: [FeatureID]] = [:]
        for (id, policy) in features {
            guard case .periodic(let interval) = policy,
                  shouldRun(id, watching: watching, menuBarBattery: menuBarBattery) else { continue }
            let effective = watching ? interval : max(interval, backgroundBatteryInterval)
            plan[effective, default: []].append(id)
        }
        return plan
    }
}
