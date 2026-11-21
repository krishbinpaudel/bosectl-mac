/// When periodic features re-read their state.
///
/// Periodic reads happen only while someone is looking: the panel is open
/// (`watching`), or, for the battery alone, the menu bar shows its level.
public enum RefreshScheduler {
    public static func shouldRun(_ feature: FeatureID, watching: Bool, menuBarBattery: Bool) -> Bool {
        watching || (menuBarBattery && feature == Battery.id)
    }
}
