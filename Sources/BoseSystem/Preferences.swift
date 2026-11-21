import Foundation
import Observation

/// User settings, stored under the same keys as BoseBuddy 1.x so upgrades
/// keep them.
@MainActor @Observable
public final class Preferences {
    enum Key {
        static let showBatteryInMenuBar = "showBatteryInMenuBar"
        static let confirmBeforeSwitch = "confirmBeforeSwitch"
        static let hasCompletedOnboarding = "hasCompletedOnboarding"
        static let showUnnamedDevices = "showUnnamedDevices"
        static let showCommandTip = "showCommandTip"
        static let preferredHeadphones = "preferredHeadphones"
        static let showDisconnectedDevices = "showDisconnectedDevices"
    }

    @ObservationIgnored private let defaults: UserDefaults

    public var showBatteryInMenuBar: Bool {
        didSet { defaults.set(showBatteryInMenuBar, forKey: Key.showBatteryInMenuBar) }
    }

    /// Ask which device to drop when both audio connections are in use.
    public var confirmBeforeSwitch: Bool {
        didSet { defaults.set(confirmBeforeSwitch, forKey: Key.confirmBeforeSwitch) }
    }

    public var hasCompletedOnboarding: Bool {
        didSet { defaults.set(hasCompletedOnboarding, forKey: Key.hasCompletedOnboarding) }
    }

    public var showUnnamedDevices: Bool {
        didSet { defaults.set(showUnnamedDevices, forKey: Key.showUnnamedDevices) }
    }

    /// The panel's hint about Spotlight / Siri commands, until dismissed.
    public var showCommandTip: Bool {
        didSet { defaults.set(showCommandTip, forKey: Key.showCommandTip) }
    }

    /// List paired devices that aren't connected to the headphones.
    public var showDisconnectedDevices: Bool {
        didSet { defaults.set(showDisconnectedDevices, forKey: Key.showDisconnectedDevices) }
    }

    /// Address of the headphones the user last chose, when several Bose
    /// headphones are paired. Automatic attach prefers them when connected.
    public var preferredHeadphones: String? {
        didSet { defaults.set(preferredHeadphones, forKey: Key.preferredHeadphones) }
    }

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        showBatteryInMenuBar = defaults.object(forKey: Key.showBatteryInMenuBar) as? Bool ?? true
        confirmBeforeSwitch = defaults.object(forKey: Key.confirmBeforeSwitch) as? Bool ?? false
        hasCompletedOnboarding = defaults.object(forKey: Key.hasCompletedOnboarding) as? Bool ?? false
        showUnnamedDevices = defaults.object(forKey: Key.showUnnamedDevices) as? Bool ?? false
        showCommandTip = defaults.object(forKey: Key.showCommandTip) as? Bool ?? true
        showDisconnectedDevices = defaults.object(forKey: Key.showDisconnectedDevices) as? Bool ?? false
        preferredHeadphones = defaults.string(forKey: Key.preferredHeadphones)
    }
}
