import BMAP
import BoseTransport
import Synchronization
import Testing
@testable import BoseKit

private func caps(_ addresses: Set<FunctionAddress>) -> CapabilitySet {
    CapabilitySet(addresses: addresses, source: .sweep)
}

/// A QC35-style 1.6: stores the level byte, replies `[level, 0x0b]`.
private func classicDevice(level: UInt8) async -> ScriptedDevice {
    let device = ScriptedDevice()
    let stored = Mutex(level)
    await device.reply(to: .init(1, 6)) { packet in
        if packet.op == .setGet, let first = packet.payload.first { stored.withLock { $0 = first } }
        return [.status(.init(1, 6), [stored.withLock { $0 }, 0x0B])]
    }
    return device
}

@Suite struct ClassicNoiseCancellingTests {
    let generic = ProductProfiles.generic

    @Test func onlyForProductsWithoutTheNewerControls() {
        #expect(ClassicNoiseCancelling.make(capabilities: caps([.init(1, 6)]), profile: generic) != nil)
        #expect(ClassicNoiseCancelling.make(capabilities: caps([.init(1, 6), .init(31, 10)]), profile: generic) == nil)
        #expect(ClassicNoiseCancelling.make(capabilities: caps([.init(1, 6), .init(31, 3)]), profile: generic) == nil)
        #expect(ClassicNoiseCancelling.make(capabilities: caps([.init(31, 10)]), profile: generic) == nil)
    }

    @Test func readsEachLevel() async throws {
        for (raw, level) in [(UInt8(0), ClassicNoiseCancelling.Level.off), (1, .high), (3, .low)] {
            let device = await classicDevice(level: raw)
            let feature = try #require(ClassicNoiseCancelling.make(capabilities: caps([.init(1, 6)]), profile: generic))
            #expect(try await feature.load(await makeContext(device, supporting: [.init(1, 6)])).level == level)
        }
    }

    @Test func setWritesTheLevelByte() async throws {
        let device = await classicDevice(level: 1)
        let feature = try #require(ClassicNoiseCancelling.make(capabilities: caps([.init(1, 6)]), profile: generic))
        let state = try await feature.set(.low, context: await makeContext(device, supporting: [.init(1, 6)]))
        #expect(await device.writes.first { $0.op == .setGet }?.payload == [3])
        #expect(state.level == .low)
    }

    @Test func unknownLevelIsMalformed() async throws {
        let device = await classicDevice(level: 7)
        let feature = try #require(ClassicNoiseCancelling.make(capabilities: caps([.init(1, 6)]), profile: generic))
        await #expect(throws: TransportError.self) {
            _ = try await feature.load(await makeContext(device, supporting: [.init(1, 6)]))
        }
    }

    @Test func notificationUpdatesLevel() throws {
        let feature = try #require(ClassicNoiseCancelling.make(capabilities: caps([.init(1, 6)]), profile: generic))
        let next = feature.reduce(.init(level: .high), notification: .status(.init(1, 6), [0, 0x0B]))
        #expect(next?.level == .off)
    }

    @Test func sweepProbesIt() {
        #expect(ClassicNoiseCancelling.addresses.contains(.init(1, 6)))
    }
}
