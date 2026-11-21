import BMAP
import BoseTransport
import Testing
@testable import BoseKit

/// A 31.6 mode record: index, 5 reserved bytes, 32-byte name, then CNC bytes.
func modeRecord(index: UInt8, name: String, cnc: UInt8, length: Int = 48) -> BMAPPacket {
    var bytes = [UInt8](repeating: 0, count: length)
    bytes[0] = index
    for (offset, byte) in name.utf8.prefix(32).enumerated() { bytes[6 + offset] = byte }
    let cncOffset = length >= 48 ? 38 : 42
    if cncOffset < length { bytes[cncOffset] = cnc }
    return .status(.init(31, 6), bytes)
}

private let modeAddresses: Set<FunctionAddress> = [.init(31, 1), .init(31, 3), .init(31, 6)]

private func loadModes(_ records: [BMAPPacket], current: UInt8 = 0) async throws -> NoiseModes.State {
    let device = ScriptedDevice()
    await device.reply(to: .init(31, 1)) { _ in records + [BMAPPacket(address: .init(31, 1), op: .result)] }
    await device.reply(to: .init(31, 3)) { _ in [.status(.init(31, 3), [current])] }
    let feature = try #require(NoiseModes.make(capabilities: .init(addresses: modeAddresses, source: .seed),
                                               profile: ProductProfiles.qcHeadphones2023))
    return try await feature.load(await makeContext(device, supporting: modeAddresses))
}

@Suite struct NoiseModesTests {
    @Test func parsesModeRecords() async throws {
        let state = try await loadModes([modeRecord(index: 1, name: "Aware", cnc: 10),
                                         modeRecord(index: 0, name: "Quiet", cnc: 0)])
        #expect(state.modes == [.init(index: 0, name: "Quiet", cncLevel: 0),
                                .init(index: 1, name: "Aware", cncLevel: 10)])
        #expect(state.current == 0)
    }

    @Test func cncOffsetForShortRecords() async throws {
        let state = try await loadModes([modeRecord(index: 0, name: "Quiet", cnc: 7, length: 44)])
        #expect(state.modes.first?.cncLevel == 7)
    }

    @Test func modeRecordTooShortIsSkipped() async throws {
        let short = BMAPPacket.status(.init(31, 6), [UInt8](repeating: 0x41, count: 30))
        let state = try await loadModes([short, modeRecord(index: 0, name: "Quiet", cnc: 0)])
        #expect(state.modes.map(\.name) == ["Quiet"])
    }

    @Test func emptyNameAboveOneSkipped() async throws {
        let state = try await loadModes([modeRecord(index: 0, name: "Quiet", cnc: 0),
                                         modeRecord(index: 1, name: "", cnc: 10),
                                         modeRecord(index: 2, name: "", cnc: 0)])
        #expect(state.modes.map(\.name) == ["Quiet", "Aware"])
    }

    @Test func unusedSlotFFSkipped() async throws {
        let state = try await loadModes([modeRecord(index: 0xFF, name: "Ghost", cnc: 0),
                                         modeRecord(index: 0, name: "Quiet", cnc: 0)])
        #expect(state.modes.map(\.index) == [0])
    }

    @Test func fallsBackToProfileNames() async throws {
        let device = ScriptedDevice() // 31.1 → unsupportedFunction
        await device.reply(to: .init(31, 3)) { _ in [.status(.init(31, 3), [1])] }
        let feature = try #require(NoiseModes.make(capabilities: .init(addresses: modeAddresses, source: .seed),
                                                   profile: ProductProfiles.qcHeadphones2023))
        let state = try await feature.load(await makeContext(device, supporting: modeAddresses))
        #expect(state.modes == [.init(index: 0, name: "Quiet", cncLevel: 0),
                                .init(index: 1, name: "Aware", cncLevel: 10)])
        #expect(state.current == 1)
    }

    @Test func currentFFIsNil() async throws {
        let state = try await loadModes([modeRecord(index: 0, name: "Quiet", cnc: 0)], current: 0xFF)
        #expect(state.current == nil)
    }

    @Test func selectConfirmsByReadBack() async throws {
        let device = ScriptedDevice()
        let reads = Counter()
        await device.reply(to: .init(31, 3)) { packet in
            if packet.op == .start { return [BMAPPacket(address: .init(31, 3), op: .result)] }
            return [.status(.init(31, 3), [reads.next() == 0 ? 0 : 1])]
        }
        let feature = try #require(NoiseModes.make(capabilities: .init(addresses: modeAddresses, source: .seed),
                                                   profile: ProductProfiles.qcHeadphones2023))
        let context = await makeContext(device, supporting: modeAddresses)
        let before = NoiseModes.State(modes: [], current: 0)
        let after = try await feature.select(1, in: before, context: context)
        #expect(after.current == 1)
        let start = await device.writes.first
        #expect(start?.op == .start)
        #expect(start?.payload == [1, 0])
    }

    @Test func modeNotificationUpdates() throws {
        let feature = try #require(NoiseModes.make(capabilities: .init(addresses: modeAddresses, source: .seed),
                                                   profile: ProductProfiles.qcHeadphones2023))
        let state = NoiseModes.State(modes: [], current: 0)
        #expect(feature.reduce(state, notification: .status(.init(31, 3), [1]))?.current == 1)
    }
}

/// Records captured from a 0x4083 (docs/devices, `bose-probe session --trace`).
private func hexRecord(_ text: String) -> [UInt8] {
    text.split(separator: " ").map { UInt8($0, radix: 16)! }
}

@Suite struct QC2ModeRecordTests {
    let profile = ProductProfiles.qc2Headphones
    let aware = hexRecord("01 00 02 00 00 01 41 77 61 72 65 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 02 0a 00 00 00 00 01")
    let quiet = hexRecord("00 00 01 00 00 01 51 75 69 65 74 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 01")
    let unused = hexRecord("04 00 00 01 00 00 4e 6f 6e 65 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 1d 0a 00 00 01 00 01")

    @Test func cncLevelReadFromProfileOffset() {
        #expect(NoiseModes.decodeRecord(aware, profile: profile) == .init(index: 1, name: "Aware", cncLevel: 10))
        #expect(NoiseModes.decodeRecord(quiet, profile: profile) == .init(index: 0, name: "Quiet", cncLevel: 0))
    }

    @Test func unconfiguredSlotsAreSkipped() {
        #expect(NoiseModes.decodeRecord(unused, profile: profile) == nil)
    }

    @Test func unknownProductDetectsTheTypedLayout() async throws {
        // An unrecognised product sending QC 2 style records: CNC from byte 42,
        // placeholder slots dropped.
        let modes = NoiseModes.decodeModes([.status(.init(31, 6), quiet), .status(.init(31, 6), aware),
                                            .status(.init(31, 6), unused)], profile: ProductProfiles.generic)
        #expect(modes == [.init(index: 0, name: "Quiet", cncLevel: 0), .init(index: 1, name: "Aware", cncLevel: 10)])
    }

    @Test func unknownProductKeepsTheLegacyLayoutForUntypedRecords() {
        let records = [modeRecord(index: 0, name: "Quiet", cnc: 0), modeRecord(index: 1, name: "Aware", cnc: 10)]
        let modes = NoiseModes.decodeModes(records, profile: ProductProfiles.generic)
        #expect(modes.map(\.cncLevel) == [0, 10])
    }

    @Test func legacyLayoutUnchangedForQCHeadphones() {
        // 0x4075 keeps the 1.x rule: CNC at 38 for 48-byte records, no slot-type check.
        let legacy = ProductProfiles.qcHeadphones2023
        #expect(NoiseModes.decodeRecord(modeRecord(index: 1, name: "Aware", cnc: 10).payload, profile: legacy)?.cncLevel == 10)
    }
}
