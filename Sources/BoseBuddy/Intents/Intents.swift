import AppIntents
import BoseBuddyCore

// Actions BoseBuddy offers to Spotlight, Siri and Shortcuts. Each is a thin
// wrapper over AppModel's command API, which resolves words against the live
// device and reports failures as CommandError (shown to the user verbatim).
// They run inside the menu bar app, which is always running.

struct SetNoiseCancellingIntent: AppIntent {
    static let title: LocalizedStringResource = "Set Noise Cancelling"
    static let description = IntentDescription("Turns noise cancelling on (the quietest mode) or off (the most aware mode).",
                                                   searchKeywords: ["ANC", "noise cancelling", "noise cancellation", "quiet", "aware", "transparency", "Bose", "headphones"])
    static let openAppWhenRun = false

    @Parameter(title: "Noise Cancelling") var state: SwitchState
    @Dependency private var model: AppModel

    static var parameterSummary: some ParameterSummary { Summary("Turn noise cancelling \(\.$state)") }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let summary = try await model.setNoiseCancellation(state.isOn)
        return .result(dialog: "\(summary)")
    }
}

struct SetNoiseCancellingLevelIntent: AppIntent {
    static let title: LocalizedStringResource = "Set Noise Cancelling Level"
    static let description = IntentDescription("Sets how strongly the headphones cancel noise, from 0 (least) to 10 (most).",
                                                   searchKeywords: ["ANC", "ANC level", "noise cancelling level", "noise", "Bose", "headphones"])
    static let openAppWhenRun = false

    @Parameter(title: "Level", inclusiveRange: (0, 10)) var level: Int
    @Dependency private var model: AppModel

    static var parameterSummary: some ParameterSummary { Summary("Set noise cancelling to \(\.$level)") }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        try await model.setNoiseCancellingStrengthCommand(level)
        return .result(dialog: "Noise cancelling is at \(level) of 10.")
    }
}

struct SetImmersiveAudioIntent: AppIntent {
    static let title: LocalizedStringResource = "Set Immersive Audio"
    static let description = IntentDescription("Sets Bose Immersive Audio to off, still (fixed in the room) or motion (follows your head).",
                                                   searchKeywords: ["spatial audio", "immersive", "3D audio", "head tracking", "Bose", "headphones"])
    static let openAppWhenRun = false

    @Parameter(title: "Immersive Audio") var setting: ImmersiveSetting
    @Dependency private var model: AppModel

    static var parameterSummary: some ParameterSummary { Summary("Set Immersive Audio to \(\.$setting)") }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        try await model.setImmersiveAudioCommand(setting.setting)
        return .result(dialog: "Immersive Audio is \(setting.rawValue).")
    }
}

struct SetShortcutButtonIntent: AppIntent {
    static let title: LocalizedStringResource = "Set Shortcut Button"
    static let description = IntentDescription("Chooses what the headphones' Shortcut button does when pressed and held.",
                                                   searchKeywords: ["shortcut button", "button", "action button", "Bose", "headphones"])
    static let openAppWhenRun = false

    @Parameter(title: "Action") var choice: ShortcutChoice
    @Dependency private var model: AppModel

    static var parameterSummary: some ParameterSummary { Summary("Set the Shortcut button to \(\.$choice)") }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        try await model.setShortcutCommand(choice.action)
        return .result(dialog: "The Shortcut button now does \(PanelTitles.shortcut(choice.action)).")
    }
}

struct SetNoiseModeIntent: AppIntent {
    static let title: LocalizedStringResource = "Set Noise Mode"
    static let description = IntentDescription("Switches the headphones to one of their noise-control modes.",
                                                   searchKeywords: ["mode", "noise mode", "quiet", "aware", "immersion", "cinema", "transparency", "ANC", "Bose", "headphones"])
    static let openAppWhenRun = false

    @Parameter(title: "Mode") var mode: NoiseModeEntity
    @Dependency private var model: AppModel

    static var parameterSummary: some ParameterSummary { Summary("Switch to \(\.$mode)") }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let selected = try await model.setNoiseMode(mode.name)
        return .result(dialog: "Switched to \(selected.name).")
    }
}

struct ConnectDeviceIntent: AppIntent {
    static let title: LocalizedStringResource = "Connect Device to Headphones"
    static let description = IntentDescription("Connects a paired phone, tablet or this Mac to the headphones, making room if both connections are in use.",
                                                   searchKeywords: ["connect", "switch device", "bluetooth", "iPhone", "iPad", "Bose", "headphones"])
    static let openAppWhenRun = false

    @Parameter(title: "Device") var device: DeviceEntity
    @Dependency private var model: AppModel

    static var parameterSummary: some ParameterSummary { Summary("Connect \(\.$device)") }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        try await model.connectDevice(named: device.isThisMac ? "this mac" : device.name)
        return .result(dialog: "Connected \(device.name).")
    }
}

struct DisconnectDeviceIntent: AppIntent {
    static let title: LocalizedStringResource = "Disconnect Device from Headphones"
    static let description = IntentDescription("Disconnects a phone, tablet or this Mac from the headphones.",
                                                   searchKeywords: ["disconnect", "bluetooth", "Bose", "headphones"])
    static let openAppWhenRun = false

    @Parameter(title: "Device") var device: DeviceEntity
    @Dependency private var model: AppModel

    static var parameterSummary: some ParameterSummary { Summary("Disconnect \(\.$device)") }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        try await model.disconnectDevice(named: device.isThisMac ? "this mac" : device.name)
        return .result(dialog: "Disconnected \(device.name).")
    }
}

struct SetMultipointIntent: AppIntent {
    static let title: LocalizedStringResource = "Set Multipoint"
    static let description = IntentDescription("Lets the headphones stay connected to two devices at once.",
                                                   searchKeywords: ["multipoint", "two devices", "dual connection", "bluetooth", "Bose", "headphones"])
    static let openAppWhenRun = false

    @Parameter(title: "Multipoint") var state: SwitchState
    @Dependency private var model: AppModel

    static var parameterSummary: some ParameterSummary { Summary("Turn multipoint \(\.$state)") }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        try await model.setMultipointEnabled(state.isOn)
        return .result(dialog: "Multipoint is \(state.isOn ? "on" : "off").")
    }
}

struct GetBatteryIntent: AppIntent {
    static let title: LocalizedStringResource = "Get Headphone Battery"
    static let description = IntentDescription("Tells you how much battery the headphones have left.",
                                                   searchKeywords: ["battery", "charge", "power", "Bose", "headphones"])
    static let openAppWhenRun = false

    @Dependency private var model: AppModel

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<Int> & ProvidesDialog {
        let status = try model.batteryStatus()
        return .result(value: status.percent, dialog: "\(status.summary)")
    }
}

/// Phrases for Siri and Spotlight. "Bose" works as the app name too (see
/// INAlternativeAppNames in Info.plist), so "Set Bose ANC off" resolves.
struct BoseBuddyShortcuts: AppShortcutsProvider {
    static var shortcutTileColor: ShortcutTileColor { .navy }

    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: SetNoiseCancellingIntent(),
            phrases: [
                "Set \(.applicationName) ANC \(\.$state)",
                "Turn \(.applicationName) ANC \(\.$state)",
                "Turn \(.applicationName) noise cancelling \(\.$state)",
                "\(.applicationName) ANC \(\.$state)",
                "Turn \(\.$state) \(.applicationName) ANC",
                "Turn \(\.$state) ANC on \(.applicationName)",
                "Turn \(\.$state) noise cancelling on \(.applicationName)",
            ],
            shortTitle: "Noise Cancelling",
            systemImageName: "ear"
        )
        AppShortcut(
            intent: SetNoiseModeIntent(),
            phrases: [
                "Set \(.applicationName) to \(\.$mode)",
                "Switch \(.applicationName) to \(\.$mode)",
                "\(.applicationName) \(\.$mode) mode",
                "Switch to \(\.$mode) on \(.applicationName)",
                "\(\.$mode) mode on \(.applicationName)",
            ],
            shortTitle: "Noise Mode",
            systemImageName: "waveform"
        )
        AppShortcut(
            intent: SetImmersiveAudioIntent(),
            phrases: [
                "Set \(.applicationName) immersive audio \(\.$setting)",
                "Set \(.applicationName) spatial audio \(\.$setting)",
                "Turn \(.applicationName) immersive audio \(\.$setting)",
                "\(.applicationName) spatial audio \(\.$setting)",
                "Set spatial audio to \(\.$setting) on \(.applicationName)",
            ],
            shortTitle: "Immersive Audio",
            systemImageName: "person.spatialaudio.fill"
        )
        AppShortcut(
            intent: SetShortcutButtonIntent(),
            phrases: [
                "Set \(.applicationName) shortcut to \(\.$choice)",
                "Set \(.applicationName) shortcut button to \(\.$choice)",
            ],
            shortTitle: "Shortcut Button",
            systemImageName: "hand.tap"
        )
        AppShortcut(
            intent: ConnectDeviceIntent(),
            phrases: [
                "Connect \(\.$device) to \(.applicationName)",
                "Switch \(.applicationName) to \(\.$device)",
            ],
            shortTitle: "Connect Device",
            systemImageName: "link"
        )
        AppShortcut(
            intent: DisconnectDeviceIntent(),
            phrases: ["Disconnect \(\.$device) from \(.applicationName)"],
            shortTitle: "Disconnect Device",
            systemImageName: "minus.circle"
        )
        AppShortcut(
            intent: GetBatteryIntent(),
            phrases: [
                "\(.applicationName) battery",
                "What's my \(.applicationName) battery",
                "Battery of my \(.applicationName)",
                "How much battery do my \(.applicationName) have",
            ],
            shortTitle: "Battery",
            systemImageName: "battery.75percent"
        )
        AppShortcut(
            intent: SetMultipointIntent(),
            phrases: [
                "Turn \(.applicationName) multipoint \(\.$state)",
                "\(.applicationName) multipoint \(\.$state)",
                "Turn \(\.$state) multipoint on \(.applicationName)",
            ],
            shortTitle: "Multipoint",
            systemImageName: "rectangle.connected.to.line.below"
        )
    }
}
