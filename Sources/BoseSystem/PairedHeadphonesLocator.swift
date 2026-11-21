import BMAP
import BoseKit
import Foundation
import IOBluetooth

/// A Bose headphone paired with this Mac.
public struct PairedHeadphones: Sendable, Equatable, Identifiable {
    public let address: BluetoothAddress
    public var name: String
    /// IOBluetooth's connection flag. Only `true` is trustworthy: on current
    /// macOS, listing paired devices resets every device object's flag to
    /// `false` for the rest of the process. Use `PairedHeadphonesLocator.attachable`,
    /// which also accepts a CoreAudio output as evidence of a connection.
    public var connected: Bool
    /// From the Device ID record; nil if macOS hasn't cached it.
    public var identity: ProductIdentity?
    public var id: BluetoothAddress { address }

    public init(address: BluetoothAddress, name: String, connected: Bool, identity: ProductIdentity?) {
        self.address = address
        self.name = name
        self.connected = connected
        self.identity = identity
    }
}

public enum PairedHeadphonesLocator {
    /// Paired Bose headphones, connected first. Runs off the main thread:
    /// the first IOBluetooth call can block on the Bluetooth permission prompt.
    public static func find() async -> [PairedHeadphones] {
        await Task.detached(priority: .utility) { scan() }.value
    }

    /// The headphones to attach to: the remembered ones if they're connected,
    /// else one IOBluetooth reports connected, else one macOS has as an audio
    /// output. nil when there's no evidence of a connection, because opening a
    /// channel to a disconnected device would page it and could take it from
    /// another device.
    public static func attachable(_ paired: [PairedHeadphones], preferred: BluetoothAddress? = nil,
                                  hasAudioRoute: (BluetoothAddress) -> Bool) -> PairedHeadphones? {
        if let preferred, let match = paired.first(where: { $0.address == preferred }),
           isAvailable(match, hasAudioRoute: hasAudioRoute) {
            return match
        }
        return paired.first(where: \.connected) ?? paired.first { hasAudioRoute($0.address) }
    }

    /// Whether there's evidence these headphones are connected to this Mac.
    public static func isAvailable(_ headphones: PairedHeadphones,
                                   hasAudioRoute: (BluetoothAddress) -> Bool) -> Bool {
        headphones.connected || hasAudioRoute(headphones.address)
    }

    /// Collapses entries that share an address (IOBluetooth lists dual-mode
    /// headphones twice), keeping any positive connection flag and identity.
    static func merge(_ entries: [PairedHeadphones]) -> [PairedHeadphones] {
        var merged: [PairedHeadphones] = []
        for entry in entries {
            if let index = merged.firstIndex(where: { $0.address == entry.address }) {
                merged[index].connected = merged[index].connected || entry.connected
                merged[index].identity = merged[index].identity ?? entry.identity
            } else {
                merged.append(entry)
            }
        }
        return merged
    }

    private static func scan() -> [PairedHeadphones] {
        let devices = (IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice]) ?? []
        let found = devices.compactMap { device -> PairedHeadphones? in
            guard let raw = device.addressString, let address = BluetoothAddress(string: raw) else { return nil }
            let name = device.name ?? ""
            let identity = DeviceIDRecord.identity(of: device)
            if let identity {
                guard identity.isBose else { return nil }
            } else {
                // No Device ID record cached: the only remaining evidence is the name.
                guard looksLikeBose(name) else { return nil }
                Log.record("No Device ID record for \(name) [\(address)]; matched by name", level: .info)
            }
            return PairedHeadphones(address: address, name: cleanName(name), connected: device.isConnected(),
                                    identity: identity)
        }
        return merge(found).sorted { lhs, rhs in
            if lhs.connected != rhs.connected { return lhs.connected }
            return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
        }
    }

    private static func looksLikeBose(_ name: String) -> Bool {
        let lower = name.lowercased()
        return lower.contains("bose") || lower.contains("quietcomfort")
    }

    /// Strips the "LE-" prefix macOS shows for the LE half of dual-mode devices.
    private static func cleanName(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let name = trimmed.hasPrefix("LE-") ? String(trimmed.dropFirst(3)) : trimmed
        return name.isEmpty ? "Bose headphones" : name
    }
}

