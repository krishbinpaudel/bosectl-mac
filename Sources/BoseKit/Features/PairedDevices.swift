import BMAP
import BoseTransport
import Foundation

/// A device in the headphones' pairing list.
public struct Peer: Identifiable, Sendable, Equatable {
    public let address: BluetoothAddress
    /// nil when the device reported no usable name.
    public var name: String?
    /// Holds one of the headphones' audio connections.
    public var connected: Bool
    /// This Mac.
    public var isLocal: Bool
    public var isBoseProduct: Bool

    public var id: BluetoothAddress { address }
    public var isUnnamed: Bool { name == nil }
    public var displayName: String { name ?? address.description }

    public init(address: BluetoothAddress, name: String?, connected: Bool, isLocal: Bool, isBoseProduct: Bool) {
        self.address = address
        self.name = name
        self.connected = connected
        self.isLocal = isLocal
        self.isBoseProduct = isBoseProduct
    }
}

/// The headphones' pairing list, and connecting / disconnecting its devices.
public struct PairedDevices: Feature {
    public struct State: Sendable, Equatable {
        /// This Mac first, then connected devices, then by name; unnamed last.
        public var peers: [Peer]
        public init(peers: [Peer]) { self.peers = peers }
    }

    static let connectAddress = FunctionAddress(4, 1)
    static let disconnectAddress = FunctionAddress(4, 2)
    static let listAddress = FunctionAddress(4, 4)
    static let infoAddress = FunctionAddress(4, 5)
    static let connectDeadline: Duration = .seconds(4)
    static let connectConfirmDeadline: Duration = .seconds(7)
    static let disconnectConfirmDeadline: Duration = .seconds(5)

    // Peer info (4.5) layout.
    static let flagsOffset = 6
    static let nameOffset = 9
    static let boseNameOffset = 10
    static let connectedFlag: UInt8 = 0x01
    static let localFlag: UInt8 = 0x02
    static let boseFlag: UInt8 = 0x04

    public static let id = FeatureID(rawValue: "pairedDevices")
    public static let readAddresses: Set<FunctionAddress> = [listAddress, infoAddress]
    public static let addresses: Set<FunctionAddress> = [listAddress, infoAddress, connectAddress, disconnectAddress]

    public static func make(capabilities: CapabilitySet, profile: ProductProfile) -> PairedDevices? {
        capabilities.supportsAll(readAddresses) ? PairedDevices() : nil
    }

    public var refreshPolicy: RefreshPolicy { .periodic(.seconds(60)) }
    public var loadPriority: Int { 3 }
    public var notificationAddresses: Set<FunctionAddress> { Self.readAddresses }

    public func load(_ context: FeatureContext) async throws(TransportError) -> State {
        let list = try await context.get(Self.listAddress)
        var peers: [Peer] = []
        for address in Self.decodeList(list) {
            peers.append(try await readPeer(address, context: context))
        }
        return State(peers: Self.sorted(peers))
    }

    /// Any change to the list or a peer's info: reload the whole list.
    public func reduce(_ state: State, notification: BMAPPacket) -> State? { nil }

    /// Asks the headphones to connect `peer`. For a remote device, returns
    /// once the device reports it connected. For this Mac, returns after the
    /// command is accepted: the caller confirms through CoreAudio, which is
    /// the real evidence that audio is available.
    public func connect(_ peer: Peer, context: FeatureContext) async throws(TransportError) -> State {
        // Some products answer only `processing` and never a final result
        // (observed on 0x4083), so acceptance is enough; the read-back below
        // is the real confirmation.
        _ = try await context.start(Self.connectAddress, [0x00] + peer.address.bytes,
                                    completion: .accepted, deadline: Self.connectDeadline)
        if !peer.isLocal {
            _ = try await context.readBack(Self.infoAddress, peer.address.bytes,
                                           deadline: Self.connectConfirmDeadline,
                                           decode: { packet throws(DecodeError) in
                                               try Self.decodeInfo(packet, address: peer.address).connected
                                           },
                                           until: { $0 })
        }
        return try await load(context)
    }

    /// Asks the headphones to drop `peer`. The device does not answer this
    /// command; a remote device is confirmed by reading its state back.
    public func disconnect(_ peer: Peer, context: FeatureContext) async throws(TransportError) -> State {
        _ = try await context.start(Self.disconnectAddress, peer.address.bytes, completion: .noReply)
        if !peer.isLocal {
            _ = try await context.readBack(Self.infoAddress, peer.address.bytes,
                                           deadline: Self.disconnectConfirmDeadline,
                                           decode: { packet throws(DecodeError) in
                                               try Self.decodeInfo(packet, address: peer.address).connected
                                           },
                                           until: { !$0 })
        }
        return try await load(context)
    }

    // MARK: - Decoding

    private func readPeer(_ address: BluetoothAddress, context: FeatureContext) async throws(TransportError) -> Peer {
        do {
            return Self.peerOrPlaceholder(try await context.get(Self.infoAddress, address.bytes), address: address)
        } catch {
            if case .linkClosed = error { throw error }
            return Self.placeholder(address)
        }
    }

    /// Layout: `[count, mac×6, mac×6, …]`; all-zero slots are empty.
    static func decodeList(_ packet: BMAPPacket) -> [BluetoothAddress] {
        var reader = ByteReader(packet.payload, context: packet.address)
        guard (try? reader.skip(1)) != nil else { return [] }
        var addresses: [BluetoothAddress] = []
        while let address = try? reader.address() {
            if !address.isZero { addresses.append(address) }
        }
        return addresses
    }

    static func decodeInfo(_ packet: BMAPPacket, address: BluetoothAddress) throws(DecodeError) -> Peer {
        var reader = ByteReader(packet.payload, context: packet.address)
        try reader.skip(flagsOffset)
        let flags = try reader.u8()
        let isBose = flags & boseFlag != 0
        let start = isBose ? boseNameOffset : nameOffset
        let name = packet.payload.count > start ? ByteReader.cString(packet.payload[start...]) : ""
        return Peer(address: address,
                    name: isAddressLike(name, address) ? nil : name,
                    connected: flags & connectedFlag != 0,
                    isLocal: flags & localFlag != 0,
                    isBoseProduct: isBose)
    }

    /// Devices without a name report their address instead, in any of the
    /// forms `00:16:A4:D0:41:BE`, `00-16-a4-d0-41-be` or `0016a4d041be`.
    static func isAddressLike(_ name: String, _ address: BluetoothAddress) -> Bool {
        guard !name.isEmpty else { return true }
        let compact = name.uppercased().filter { $0 != ":" && $0 != "-" }
        return compact == address.description.filter { $0 != ":" }
    }

    static func peerOrPlaceholder(_ packet: BMAPPacket, address: BluetoothAddress) -> Peer {
        (try? decodeInfo(packet, address: address)) ?? placeholder(address)
    }

    static func placeholder(_ address: BluetoothAddress) -> Peer {
        Peer(address: address, name: nil, connected: false, isLocal: false, isBoseProduct: false)
    }

    static func sorted(_ peers: [Peer]) -> [Peer] {
        peers.sorted { lhs, rhs in
            if lhs.isLocal != rhs.isLocal { return lhs.isLocal }
            if lhs.connected != rhs.connected { return lhs.connected }
            switch (lhs.name, rhs.name) {
            case let (l?, r?): return l.localizedCaseInsensitiveCompare(r) == .orderedAscending
            case (.some, nil): return true
            case (nil, .some): return false
            case (nil, nil): return lhs.address.description < rhs.address.description
            }
        }
    }
}

