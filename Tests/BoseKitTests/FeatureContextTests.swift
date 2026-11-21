import BMAP
import BoseTransport
import Synchronization
import Testing
@testable import BoseKit

/// Builds a context over a scripted device with the given capabilities.
func makeContext(_ device: ScriptedDevice, supporting addresses: Set<FunctionAddress>) async
    -> FeatureContext {
    let correlator = RequestCorrelator(channel: device)
    await correlator.start()
    return FeatureContext(correlator: correlator,
                          capabilities: CapabilitySet(addresses: addresses, source: .seed),
                          hub: NotificationHub())
}

@Suite struct FeatureContextTests {
    @Test func contextRefusesUnsupportedAddress() async {
        let device = ScriptedDevice()
        let context = await makeContext(device, supporting: [.init(2, 2)])
        await #expect(throws: TransportError.unsupported(.init(1, 7))) {
            try await context.get(.init(1, 7))
        }
        #expect(await device.writes.isEmpty)
    }

    @Test func getReturnsReplyAndSurfacesDeviceErrors() async throws {
        let device = ScriptedDevice()
        await device.reply(to: .init(2, 2)) { _ in [.status(.init(2, 2), [42])] }
        let context = await makeContext(device, supporting: [.init(2, 2), .init(2, 3)])
        #expect(try await context.get(.init(2, 2)).payload == [42])
        // No handler for 2.3: the scripted device answers unsupportedFunction.
        await #expect(throws: TransportError.device(.unsupportedFunction, .init(2, 3))) {
            try await context.get(.init(2, 3))
        }
    }

    @Test func readBackStopsWhenConditionHolds() async throws {
        let device = ScriptedDevice()
        let answers = Counter()
        await device.reply(to: .init(4, 5)) { _ in
            let n = answers.next()
            return [.status(.init(4, 5), [n >= 2 ? 1 : 0])]
        }
        let context = await makeContext(device, supporting: [.init(4, 5)])
        let connected = try await context.readBack(.init(4, 5), deadline: .seconds(3),
                                                   decode: { $0.payload.first == 1 },
                                                   until: { $0 })
        #expect(connected)
        #expect(await device.writes.count == 3)
    }

    @Test func readBackTimesOut() async {
        let device = ScriptedDevice()
        await device.reply(to: .init(4, 5)) { _ in [.status(.init(4, 5), [0])] }
        let context = await makeContext(device, supporting: [.init(4, 5)])
        await #expect(throws: TransportError.timeout(.init(4, 5))) {
            try await context.readBack(.init(4, 5), deadline: .milliseconds(500),
                                       decode: { $0.payload.first == 1 }, until: { $0 })
        }
    }

    @Test func readBackSurfacesDecodeErrors() async {
        let device = ScriptedDevice()
        await device.reply(to: .init(4, 5)) { _ in [.status(.init(4, 5), [])] }
        let context = await makeContext(device, supporting: [.init(4, 5)])
        await #expect(throws: TransportError.self) {
            try await context.readBack(.init(4, 5), deadline: .seconds(1),
                                       decode: { packet throws(DecodeError) in
                                           var reader = ByteReader(packet.payload, context: packet.address)
                                           return try reader.u8()
                                       }, until: { _ in true })
        }
    }

    @Test func awaitNotificationMatches() async throws {
        let device = ScriptedDevice()
        let context = await makeContext(device, supporting: [.init(2, 2)])
        async let note = context.awaitNotification(at: .init(2, 2), deadline: .seconds(1)) { _ in true }
        try await Task.sleep(for: .milliseconds(20))
        await context.hub.publish(.status(.init(2, 2), [42]))
        #expect(try await note.payload == [42])
    }

    @Test func awaitNotificationTimesOut() async {
        let device = ScriptedDevice()
        let context = await makeContext(device, supporting: [.init(2, 2)])
        await #expect(throws: TransportError.timeout(.init(2, 2))) {
            try await context.awaitNotification(at: .init(2, 2), deadline: .milliseconds(100)) { _ in true }
        }
    }
}

/// Thread-safe monotonically increasing counter for scripted handlers.
final class Counter: Sendable {
    private let value = Mutex(0)
    func next() -> Int { value.withLock { current in defer { current += 1 }; return current } }
}

