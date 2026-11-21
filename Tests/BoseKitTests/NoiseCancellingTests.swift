import BMAP
import BoseTransport
import Synchronization
import Testing
@testable import BoseKit

/// 31.10 captured on a 0x4083 (byte 0 = level, 10 aware … 0 maximum; byte 4 = on/off),
/// verified by writing: level 5 → 1.5 read 0b 05 03; byte 4 = 0 turned cancelling off.
@Suite struct NoiseCancellingTests {
    let address = FunctionAddress(31, 10)

    private func feature() throws -> NoiseCancelling {
        try #require(NoiseCancelling.make(capabilities: .init(addresses: [.init(31, 10)], source: .seed),
                                          profile: ProductProfiles.qc2Headphones))
    }

    @Test func decodesCapturedValues() throws {
        #expect(try NoiseCancelling.decode(.status(address, [0x0a, 0, 0, 0, 1])) == .init(strength: 0, enabled: true))
        #expect(try NoiseCancelling.decode(.status(address, [0x00, 0, 0, 0, 1])) == .init(strength: 10, enabled: true))
        #expect(try NoiseCancelling.decode(.status(address, [0x05, 0, 0, 0, 0])) == .init(strength: 5, enabled: false))
    }

    @Test func shortPayloadIsMalformed() {
        #expect(throws: DecodeError.self) { try NoiseCancelling.decode(.status(address, [0x0a, 0, 0])) }
    }

    @Test func strengthWritesInvertedLevelKeepingOtherBytes() async throws {
        let live = LiveBytes([0x0a, 0x00, 0x02, 0x00, 0x01])
        let device = live.device(address)
        let state = try await feature().set(strength: 7, context: await makeContext(device, supporting: [address]))
        #expect(state == .init(strength: 7, enabled: true))
        #expect(live.bytes == [0x03, 0x00, 0x02, 0x00, 0x01])
    }

    @Test func strengthIsClamped() async throws {
        let live = LiveBytes([0x0a, 0, 0, 0, 1])
        _ = try await feature().set(strength: 42, context: await makeContext(live.device(address), supporting: [address]))
        #expect(live.bytes[0] == 0)
    }

    @Test func enabledFlagIsByteFour() async throws {
        let live = LiveBytes([0x05, 0, 0, 0, 1])
        let state = try await feature().set(enabled: false, context: await makeContext(live.device(address), supporting: [address]))
        #expect(state.enabled == false)
        #expect(live.bytes == [0x05, 0, 0, 0, 0])
    }

    @Test func concurrentWritesToLiveSettingsDoNotUndoEachOther() async throws {
        // Immersive Audio and noise cancelling share 31.10; each write is a
        // read-modify-write, so they must be serialized.
        let live = LiveBytes([0x0a, 0, 0, 0, 1])
        let context = await makeContext(live.device(address), supporting: [address])
        let immersive = try #require(ImmersiveAudio.make(capabilities: context.capabilities, profile: ProductProfiles.qc2Headphones))
        let cancelling = try feature()
        async let a = immersive.set(.motion, context: context)
        async let b = cancelling.set(strength: 10, context: context)
        _ = try await (a, b)
        #expect(live.bytes == [0x00, 0, 0x02, 0, 1])
    }
}

/// A stateful 31.10 for tests: GET returns the bytes, setGet replaces them.
final class LiveBytes: Sendable {
    private let storage: Mutex<[UInt8]>
    init(_ bytes: [UInt8]) { storage = Mutex(bytes) }
    var bytes: [UInt8] { storage.withLock { $0 } }

    func device(_ address: FunctionAddress) -> ScriptedDevice {
        ScriptedDevice(handlers: [address: { packet in
            if packet.op == .setGet { self.storage.withLock { $0 = packet.payload } }
            return [.status(address, self.bytes)]
        }])
    }
}
