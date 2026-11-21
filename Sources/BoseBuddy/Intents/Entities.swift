import AppIntents
import BoseBuddyCore
import BoseKit

/// One of the headphones' noise-control modes, as read from the device.
struct NoiseModeEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Noise Mode"
    static let defaultQuery = NoiseModeQuery()

    let id: Int
    let name: String

    init(_ mode: NoiseModes.Mode) {
        id = mode.index
        name = mode.name
    }

    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }
}

struct NoiseModeQuery: EntityStringQuery {
    @Dependency private var model: AppModel

    @MainActor
    func entities(for identifiers: [Int]) async throws -> [NoiseModeEntity] {
        model.availableModes.filter { identifiers.contains($0.index) }.map(NoiseModeEntity.init)
    }

    @MainActor
    func entities(matching string: String) async throws -> [NoiseModeEntity] {
        CommandResolver.mode(for: string, in: model.availableModes).map { [NoiseModeEntity($0)] } ?? []
    }

    @MainActor
    func suggestedEntities() async throws -> [NoiseModeEntity] {
        model.availableModes.map(NoiseModeEntity.init)
    }
}

/// A device paired with the headphones (a phone, a tablet, this Mac).
struct DeviceEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Headphone Device"
    static let defaultQuery = DeviceQuery()

    /// The Bluetooth address, which is stable across renames.
    let id: String
    let name: String
    let isThisMac: Bool

    init(_ peer: Peer) {
        id = peer.address.description
        name = peer.isLocal ? "This Mac" : peer.displayName
        isThisMac = peer.isLocal
    }

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)", image: .init(systemName: isThisMac ? "laptopcomputer" : "iphone"))
    }
}

struct DeviceQuery: EntityStringQuery {
    @Dependency private var model: AppModel

    @MainActor
    func entities(for identifiers: [String]) async throws -> [DeviceEntity] {
        model.availablePeers.filter { identifiers.contains($0.address.description) }.map(DeviceEntity.init)
    }

    @MainActor
    func entities(matching string: String) async throws -> [DeviceEntity] {
        CommandResolver.peer(named: string, in: model.availablePeers).map { [DeviceEntity($0)] } ?? []
    }

    @MainActor
    func suggestedEntities() async throws -> [DeviceEntity] {
        model.availablePeers.filter { !$0.isUnnamed || $0.isLocal }.map(DeviceEntity.init)
    }
}

/// Immersive Audio settings, for "Set Bose immersive audio to motion".
enum ImmersiveSetting: String, AppEnum {
    case off
    case still
    case motion

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Immersive Audio"
    static let caseDisplayRepresentations: [ImmersiveSetting: DisplayRepresentation] = [
        .off: DisplayRepresentation(title: "Off", synonyms: ["disabled", "none"]),
        .still: DisplayRepresentation(title: "Still", synonyms: ["fixed", "static", "room"]),
        .motion: DisplayRepresentation(title: "Motion", synonyms: ["moving", "head tracking", "tracking", "on"]),
    ]

    var setting: ImmersiveAudio.Setting {
        switch self {
        case .off: .off
        case .still: .still
        case .motion: .motion
        }
    }
}

/// Shortcut button actions, for "Set Bose shortcut to Spotify".
enum ShortcutChoice: String, AppEnum {
    case immersiveAudio
    case voiceAssistant
    case spotifyTap
    case off

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Shortcut Action"
    static let caseDisplayRepresentations: [ShortcutChoice: DisplayRepresentation] = [
        .immersiveAudio: DisplayRepresentation(title: "Immersive Audio", synonyms: ["spatial audio", "immersive"]),
        .voiceAssistant: DisplayRepresentation(title: "Voice Assistant", synonyms: ["siri", "assistant", "voice"]),
        .spotifyTap: DisplayRepresentation(title: "Spotify Tap", synonyms: ["spotify"]),
        .off: DisplayRepresentation(title: "Off", synonyms: ["nothing", "disabled", "none"]),
    ]

    var action: ShortcutButton.Action {
        switch self {
        case .immersiveAudio: .immersiveAudio
        case .voiceAssistant: .voiceAssistant
        case .spotifyTap: .spotifyTap
        case .off: .off
        }
    }
}

/// On / off, for phrases like "set Bose ANC off".
enum SwitchState: String, AppEnum {
    case on
    case off

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "State"
    static let caseDisplayRepresentations: [SwitchState: DisplayRepresentation] = [
        .on: DisplayRepresentation(title: "On", synonyms: ["enable", "enabled", "max"]),
        .off: DisplayRepresentation(title: "Off", synonyms: ["disable", "disabled", "transparency"]),
    ]

    var isOn: Bool { self == .on }
}
