import BMAP
import BoseTransport
import Synchronization
import Testing
@testable import BoseKit

func addr(_ string: String) -> BluetoothAddress { BluetoothAddress(string: string)! }

/// A 4.5 reply: `[mac×6, flags, 0, 0, (0 if Bose), name…, 0]`.
func peerInfo(_ address: BluetoothAddress, connected: Bool = false, local: Bool = false,
              bose: Bool = false, name: String) -> BMAPPacket {
    var flags: UInt8 = 0
    if connected { flags |= 0x01 }
    if local { flags |= 0x02 }
    if bose { flags |= 0x04 }
    var bytes = address.bytes + [flags, 0, 0]
    if bose { bytes.append(0) }
    bytes += Array(name.utf8) + [0]
    return .status(.init(4, 5), bytes)
}

func peerList(_ addresses: [BluetoothAddress]) -> BMAPPacket {
    .status(.init(4, 4), [UInt8(addresses.count)] + addresses.flatMap(\.bytes))
}

private let peerAddresses: Set<FunctionAddress> = [.init(4, 1), .init(4, 2), .init(4, 4), .init(4, 5)]
private let mac = addr("50:ED:3C:07:78:DE")
private let phone = addr("04:2E:C1:4E:77:3D")
private let pad = addr("60:F5:49:25:AC:E1")
private let unnamed = addr("00:16:A4:D0:41:BE")

private func feature() throws -> PairedDevices {
    try #require(PairedDevices.make(capabilities: .init(addresses: peerAddresses, source: .seed),
                                    profile: ProductProfiles.qcHeadphones2023))
}

/// A scripted device whose peer table can be mutated by handlers.
private func device(_ table: PeerTable, order: [BluetoothAddress]) async -> ScriptedDevice {
    let device = ScriptedDevice()
    await device.reply(to: .init(4, 4)) { _ in [peerList(order)] }
    await device.reply(to: .init(4, 5)) { packet in
        guard let key = BluetoothAddress(bytes: packet.payload) else { return [] }
        return table.get(key).map { [$0] } ?? [BMAPPacket(address: .init(4, 5), op: .error, payload: [11])]
    }
    return device
}

/// Mutable peer table shared between a test and its scripted handlers.
final class PeerTable: Sendable {
    private let entries: Mutex<[BluetoothAddress: BMAPPacket]>
    init(_ initial: [BluetoothAddress: BMAPPacket]) { entries = Mutex(initial) }
    func get(_ key: BluetoothAddress) -> BMAPPacket? { entries.withLock { $0[key] } }
    func set(_ key: BluetoothAddress, _ value: BMAPPacket) { entries.withLock { $0[key] = value } }
}

@Suite struct PairedDevicesTests {
    @Test func parsesPeerListSkippingZero() async throws {
        let device = ScriptedDevice()
        let zero = BluetoothAddress(bytes: [0, 0, 0, 0, 0, 0])!
        await device.reply(to: .init(4, 4)) { _ in [peerList([phone, zero, pad])] }
        await device.reply(to: .init(4, 5)) { packet in
            [peerInfo(BluetoothAddress(bytes: packet.payload)!, name: "x")]
        }
        let state = try await feature().load(await makeContext(device, supporting: peerAddresses))
        #expect(Set(state.peers.map(\.address)) == [phone, pad])
    }

    @Test func parsesPeerInfoFlags() throws {
        let peer = try PairedDevices.decodeInfo(peerInfo(mac, connected: true, local: true, name: "MacBook"), address: mac)
        #expect(peer == Peer(address: mac, name: "MacBook", connected: true, isLocal: true, isBoseProduct: false))
    }

    @Test func boseProductNameOffset() throws {
        let peer = try PairedDevices.decodeInfo(peerInfo(pad, bose: true, name: "QC Ultra"), address: pad)
        #expect(peer.name == "QC Ultra")
        #expect(peer.isBoseProduct)
    }

    @Test func nameEqualToAddressIsUnnamed() throws {
        let peer = try PairedDevices.decodeInfo(peerInfo(unnamed, name: "00:16:A4:D0:41:BE"), address: unnamed)
        #expect(peer.name == nil)
        #expect(peer.isUnnamed)
    }

    @Test func nameEqualToAddressInAnyFormIsUnnamed() throws {
        for form in ["00-16-A4-D0-41-BE", "0016a4d041be"] {
            let peer = try PairedDevices.decodeInfo(peerInfo(unnamed, name: form), address: unnamed)
            #expect(peer.name == nil, "\(form)")
        }
    }

    @Test func shortPeerInfoYieldsUnnamedPeer() {
        let peer = PairedDevices.peerOrPlaceholder(.status(.init(4, 5), [1, 2, 3, 4, 5]), address: pad)
        #expect(peer == Peer(address: pad, name: nil, connected: false, isLocal: false, isBoseProduct: false))
    }

    @Test func peerSortOrder() async throws {
        let table = PeerTable([
            unnamed: peerInfo(unnamed, name: ""),
            pad: peerInfo(pad, name: "aPad"),
            phone: peerInfo(phone, connected: true, name: "iPhone"),
            mac: peerInfo(mac, local: true, name: "MacBook Air"),
        ])
        let device = await device(table, order: [unnamed, pad, phone, mac])
        let state = try await feature().load(await makeContext(device, supporting: peerAddresses))
        #expect(state.peers.map(\.address) == [mac, phone, pad, unnamed])
    }

    @Test func unreadablePeerBecomesPlaceholder() async throws {
        let table = PeerTable([phone: peerInfo(phone, name: "iPhone")])
        let device = await device(table, order: [phone, pad]) // pad → error 11
        let state = try await feature().load(await makeContext(device, supporting: peerAddresses))
        #expect(state.peers.last == Peer(address: pad, name: nil, connected: false, isLocal: false, isBoseProduct: false))
    }

    @Test func connectWaitsForConnectedFlag() async throws {
        let table = PeerTable([pad: peerInfo(pad, name: "aPad")])
        let device = await device(table, order: [pad])
        let reads = Counter()
        await device.reply(to: .init(4, 5)) { _ in
            let connected = reads.next() >= 2
            return [peerInfo(pad, connected: connected, name: "aPad")]
        }
        await device.reply(to: .init(4, 1)) { _ in [BMAPPacket(address: .init(4, 1), op: .result)] }
        let context = await makeContext(device, supporting: peerAddresses)
        let target = Peer(address: pad, name: "aPad", connected: false, isLocal: false, isBoseProduct: false)
        let state = try await feature().connect(target, context: context)
        #expect(state.peers.first?.connected == true)
        let connects = await device.writes.filter { $0.address == .init(4, 1) }
        #expect(connects.map(\.payload) == [[0x00] + pad.bytes])
    }

    @Test func connectAcceptedByProcessingThenConfirmed() async throws {
        let table = PeerTable([pad: peerInfo(pad, name: "aPad")])
        let device = await device(table, order: [pad])
        await device.reply(to: .init(4, 1)) { _ in
            table.set(pad, peerInfo(pad, connected: true, name: "aPad"))
            return [BMAPPacket(address: .init(4, 1), op: .processing, payload: pad.bytes)]
        }
        let context = await makeContext(device, supporting: peerAddresses)
        let target = Peer(address: pad, name: "aPad", connected: false, isLocal: false, isBoseProduct: false)
        let started = ContinuousClock.now
        let state = try await feature().connect(target, context: context)
        #expect(state.peers.first?.connected == true)
        #expect(ContinuousClock.now - started < .seconds(2))
    }

    @Test func connectDeviceErrorSurfaces() async throws {
        let device = ScriptedDevice()
        await device.reply(to: .init(4, 1)) { _ in [BMAPPacket(address: .init(4, 1), op: .error, payload: [8])] }
        let context = await makeContext(device, supporting: peerAddresses)
        let target = Peer(address: pad, name: "aPad", connected: false, isLocal: false, isBoseProduct: false)
        await #expect(throws: TransportError.device(.temporaryFailure, .init(4, 1))) {
            try await feature().connect(target, context: context)
        }
    }

    @Test func localPeerConnectDoesNotWaitForFlag() async throws {
        let table = PeerTable([mac: peerInfo(mac, local: true, name: "Mac")])
        let device = await device(table, order: [mac])
        await device.reply(to: .init(4, 1)) { _ in [BMAPPacket(address: .init(4, 1), op: .result)] }
        let context = await makeContext(device, supporting: peerAddresses)
        let local = Peer(address: mac, name: "Mac", connected: false, isLocal: true, isBoseProduct: false)
        _ = try await feature().connect(local, context: context)
        // One 4.5 read for the reload, none for a connected-flag read-back.
        #expect(await device.writes.filter { $0.address == .init(4, 5) }.count == 1)
    }

    @Test func disconnectSendsWithoutReplyAndConfirms() async throws {
        let table = PeerTable([phone: peerInfo(phone, connected: true, name: "iPhone")])
        let device = await device(table, order: [phone])
        await device.reply(to: .init(4, 2)) { _ in
            table.set(phone, peerInfo(phone, connected: false, name: "iPhone"))
            return []
        }
        let context = await makeContext(device, supporting: peerAddresses)
        let target = Peer(address: phone, name: "iPhone", connected: true, isLocal: false, isBoseProduct: false)
        let state = try await feature().disconnect(target, context: context)
        #expect(state.peers.first?.connected == false)
        #expect(await device.writes.first { $0.address == .init(4, 2) }?.payload == phone.bytes)
    }

    @Test func notificationsRequestReload() throws {
        let feature = try feature()
        #expect(feature.notificationAddresses == [.init(4, 4), .init(4, 5)])
        #expect(feature.reduce(.init(peers: []), notification: .status(.init(4, 4), [0])) == nil)
    }
}

@Suite struct PeerSwitchPolicyTests {
    let local = Peer(address: mac, name: "Mac", connected: false, isLocal: true, isBoseProduct: false)
    let iPhone = Peer(address: phone, name: "iPhone", connected: true, isLocal: false, isBoseProduct: false)
    let iPad = Peer(address: pad, name: "iPad", connected: false, isLocal: false, isBoseProduct: false)

    @Test func policyUnderCapacity() {
        let input = PeerSwitchPolicy.Input(peers: [local, iPhone, iPad], target: iPad, macAudioActive: false, askUser: false)
        #expect(PeerSwitchPolicy.decide(input) == .connectDirectly)
    }

    @Test func policyDropsNonLocal() {
        let input = PeerSwitchPolicy.Input(peers: [local, iPhone, iPad], target: iPad, macAudioActive: true, askUser: false)
        #expect(PeerSwitchPolicy.decide(input) == .dropThenConnect(drop: iPhone))
    }

    @Test func policyAsks() {
        let input = PeerSwitchPolicy.Input(peers: [local, iPhone, iPad], target: iPad, macAudioActive: true, askUser: true)
        #expect(PeerSwitchPolicy.decide(input) == .askUser(candidates: [local, iPhone]))
    }

    @Test func policyMacAudioInactiveNotCounted() {
        let input = PeerSwitchPolicy.Input(peers: [local, iPhone], target: local, macAudioActive: false, askUser: false)
        #expect(PeerSwitchPolicy.decide(input) == .connectDirectly)
    }
}
