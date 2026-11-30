import BMAP
import BoseTransport
import Synchronization
import Testing
@testable import BoseKit

private let qc = ProductProfiles.qcHeadphones2023

private func make<F: Feature>(_ type: F.Type, _ addresses: Set<FunctionAddress>) throws -> F {
    try #require(F.make(capabilities: .init(addresses: addresses, source: .seed), profile: qc))
}

/// Echoes a setGet back as a status, so the reply reflects what was written.
private let eqBytes: [UInt8] = [0xF6, 10, 0, 0, 5, 5, 0, 1, 0xF6, 10, 3, 2]

@Suite struct EqualizerTests {
    @Test func eqParsesGroupsSkippingInvalid() async throws {
        let device = ScriptedDevice()
        await device.reply(to: .init(1, 7)) { _ in [.status(.init(1, 7), eqBytes)] }
        let feature = try make(Equalizer.self, [.init(1, 7)])
        let state = try await feature.load(await makeContext(device, supporting: [.init(1, 7)]))
        #expect(state.bands == [.init(id: 0, name: "Bass", range: -10...10, value: 0),
                                .init(id: 2, name: "Treble", range: -10...10, value: 3)])
    }

    @Test func eqSetClampsAndEncodes() async throws {
        let device = ScriptedDevice()
        await device.reply(to: .init(1, 7)) { _ in [.status(.init(1, 7), eqBytes)] }
        let feature = try make(Equalizer.self, [.init(1, 7)])
        let context = await makeContext(device, supporting: [.init(1, 7)])
        let state = try await feature.load(context)
        _ = try await feature.set(band: 0, to: 15, in: state, context: context)
        let write = await device.writes.first { $0.op == .setGet }
        #expect(write?.payload == [10, 0])
    }

    @Test func eqSetEncodesNegative() async throws {
        let device = ScriptedDevice()
        await device.reply(to: .init(1, 7)) { _ in [.status(.init(1, 7), eqBytes)] }
        let feature = try make(Equalizer.self, [.init(1, 7)])
        let context = await makeContext(device, supporting: [.init(1, 7)])
        let state = try await feature.load(context)
        _ = try await feature.set(band: 2, to: -4, in: state, context: context)
        #expect(await device.writes.first { $0.op == .setGet }?.payload == [0xFC, 2])
    }

    @Test func eqSetUnknownBandIsRejected() async throws {
        let device = ScriptedDevice()
        let feature = try make(Equalizer.self, [.init(1, 7)])
        let context = await makeContext(device, supporting: [.init(1, 7)])
        let state = Equalizer.State(bands: [])
        await #expect(throws: TransportError.self) { try await feature.set(band: 9, to: 0, in: state, context: context) }
        #expect(await device.writes.isEmpty)
    }

    @Test func eqCoalescesRapidSets() async throws {
        let coalescer = EQWriteCoalescer()
        let sent = Mutex<[Int]>([])
        try await withThrowingTaskGroup(of: Void.self) { group in
            for value in 1...10 {
                group.addTask {
                    _ = try await coalescer.submit(band: 0, value: value) { _, value throws(TransportError) in
                        sent.withLock { $0.append(value) }
                        try? await Task.sleep(for: .milliseconds(100))
                    }
                }
                try await Task.sleep(for: .milliseconds(5))
            }
            try await group.waitForAll()
        }
        let writes = sent.withLock { $0 }
        #expect(writes.count <= 2)
        #expect(writes.last == 10)
    }

    @Test func eqCoalescerKeepsBandsIndependent() async throws {
        let coalescer = EQWriteCoalescer()
        let sent = Mutex<[[Int]]>([])
        async let a: Bool = coalescer.submit(band: 0, value: 1) { band, value throws(TransportError) in
            sent.withLock { $0.append([band, value]) }
            try? await Task.sleep(for: .milliseconds(50))
        }
        async let b: Bool = coalescer.submit(band: 1, value: 2) { band, value throws(TransportError) in
            sent.withLock { $0.append([band, value]) }
        }
        _ = try await (a, b)
        #expect(Set(sent.withLock { $0 }) == [[0, 1], [1, 2]])
    }
}

@Suite struct SimpleSettingsTests {
    @Test func sidetoneLoadsAndUsesEnableByte() async throws {
        let device = ScriptedDevice()
        await device.reply(to: .init(1, 11)) { packet in
            packet.op == .setGet ? [.status(.init(1, 11), packet.payload)] : [.status(.init(1, 11), [1, 1])]
        }
        let feature = try make(Sidetone.self, [.init(1, 11)])
        let context = await makeContext(device, supporting: [.init(1, 11)])
        #expect(try await feature.load(context) == Sidetone.State(level: 1))
        let after = try await feature.set(2, context: context)
        #expect(after.level == 2)
        #expect(await device.writes.last?.payload == [1, 2])
    }

    @Test func multipointDecodesBitZero() async throws {
        // Captured on a 0x4083: 07 while on; writing [0] turns it off and reads back 06.
        let device = ScriptedDevice()
        await device.reply(to: .init(1, 10)) { _ in [.status(.init(1, 10), [0x07])] }
        let feature = try make(Multipoint.self, [.init(1, 10)])
        let context = await makeContext(device, supporting: [.init(1, 10)])
        #expect(try await feature.load(context).enabled)
        await device.reply(to: .init(1, 10)) { _ in [.status(.init(1, 10), [0x06])] }
        #expect(try await feature.load(context).enabled == false)
    }

    @Test func multipointSetEncodesAndDecodesReply() async throws {
        let device = ScriptedDevice()
        await device.reply(to: .init(1, 10)) { _ in [.status(.init(1, 10), [0x00])] }
        let feature = try make(Multipoint.self, [.init(1, 10)])
        let context = await makeContext(device, supporting: [.init(1, 10)])
        let after = try await feature.set(false, context: context)
        #expect(after.enabled == false)
        #expect(await device.writes.last?.payload == [0])
    }

    @Test func powerOffSendsNoReply() async throws {
        let device = ScriptedDevice()
        await device.reply(to: .init(7, 4)) { _ in [] }
        let feature = try make(Power.self, [.init(7, 4)])
        try await feature.powerOff(context: await makeContext(device, supporting: [.init(7, 4)]))
        #expect(await device.writes == [BMAPPacket(address: .init(7, 4), op: .start, payload: [0])])
    }

    @Test func pairingModeEnter() async throws {
        let device = ScriptedDevice()
        await device.reply(to: .init(4, 8)) { _ in [BMAPPacket(address: .init(4, 8), op: .result)] }
        let feature = try make(PairingMode.self, [.init(4, 8)])
        let context = await makeContext(device, supporting: [.init(4, 8)])
        #expect(try await feature.load(context).active == false)
        #expect(await device.writes.isEmpty)
        #expect(try await feature.enter(context: context).active)
        #expect(await device.writes.last?.payload == [1])
        #expect(PairingMode.readAddresses.isEmpty)
    }
}

/// Auto-Off (1.4). Captured on a 0x4083 (firmware 10.12.14) while changing it
/// in the Bose app: Never `00 00 00`, 20 min `14 00 00`, 3 h `b4 00 00`; a
/// setGet of `3c 00 00` was accepted and read back as 1 hour. QC35-era
/// headphones use one minutes byte (based-connect).
@Suite struct AutoOffTests {
    private func load(_ payload: [UInt8]) async throws -> (AutoOff, FeatureContext, ScriptedDevice, AutoOff.State) {
        let device = ScriptedDevice()
        await device.reply(to: .init(1, 4)) { packet in
            [.status(.init(1, 4), packet.op == .setGet ? packet.payload : payload)]
        }
        let feature = try make(AutoOff.self, [.init(1, 4)])
        let context = await makeContext(device, supporting: [.init(1, 4)])
        return (feature, context, device, try await feature.load(context))
    }

    @Test func readsMinutesFromTheNewerLayout() async throws {
        #expect(try await load([0x00, 0x00, 0x00]).3.minutes == 0)
        #expect(try await load([0x14, 0x00, 0x00]).3.minutes == 20)
        #expect(try await load([0xB4, 0x00, 0x00]).3.minutes == 180)
    }

    @Test func readsTheClassicOneByteLayout() async throws {
        #expect(try await load([0x14]).3.minutes == 20)
    }

    @Test func writesInTheLayoutTheHeadphonesUse() async throws {
        let (feature, context, device, state) = try await load([0x14, 0x00, 0x00])
        let after = try await feature.set(60, from: state, context: context)
        #expect(after.minutes == 60)
        #expect(await device.writes.last?.payload == [0x3C, 0x00, 0x00])

        let (classic, classicContext, classicDevice, classicState) = try await load([0x14])
        _ = try await classic.set(180, from: classicState, context: classicContext)
        #expect(await classicDevice.writes.last?.payload == [0xB4])
    }

    @Test func offersTheBoseAppChoices() {
        #expect(AutoOff.choices == [0, 5, 20, 40, 60, 180])
    }

    @Test func rejectsAValueTheHeadphonesDontOffer() async throws {
        let (feature, context, device, state) = try await load([0x14, 0x00, 0x00])
        let writesBefore = await device.writes.count
        await #expect(throws: TransportError.self) { try await feature.set(7, from: state, context: context) }
        #expect(await device.writes.count == writesBefore)
    }
}
