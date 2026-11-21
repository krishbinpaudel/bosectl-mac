import BMAP
import BoseTransport
import Testing
@testable import BoseKit

private func resolve(_ device: ScriptedDevice, profile: ProductProfile,
                     sweep: Set<FunctionAddress> = []) async -> CapabilitySet {
    let correlator = RequestCorrelator(channel: device)
    await correlator.start()
    return await CapabilityResolver.resolve(correlator: correlator, profile: profile,
                                            knownProduct: profile.identity != nil,
                                            sweepAddresses: sweep)
}

/// Bytes captured from a QC 2 (0x4083, firmware 10.12.14): 0.2 → 87 cc 23 ff.
/// Every block set here answered its N.1 GET as existing, and every block
/// clear answered "unsupported block" (docs/devices/probe-1795234350.json).
private let qc2Listing: [UInt8] = [0x87, 0xCC, 0x23, 0xFF]
private let qc2Blocks: Set<UInt8> = [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 13, 18, 19, 22, 23, 24, 25, 26, 31]

@Suite struct CapabilityResolverTests {
    let qc = ProductProfiles.qcHeadphones2023

    @Test func listingIsABigEndianBitmaskOfBlocks() throws {
        #expect(try FunctionBlockListing.decode(qc2Listing) == qc2Blocks)
        #expect(try FunctionBlockListing.decode([0x00, 0x01]) == [0])
        #expect(try FunctionBlockListing.decode([0x01, 0x00]) == [8])
        #expect(try FunctionBlockListing.decode([]) == [])
    }

    @Test func knownProductUsesItsSeedWithoutQueries() async {
        let device = ScriptedDevice()
        await device.reply(to: .init(0, 2)) { _ in [.status(.init(0, 2), qc2Listing)] }
        let caps = await resolve(device, profile: qc)
        #expect(caps.addresses == qc.seedCapabilities)
        #expect(caps.source == .seed)
        #expect(await device.writes.isEmpty)
    }

    @Test func unknownProductSweepsOnlyListedBlocks() async {
        let device = ScriptedDevice()
        await device.reply(to: .init(0, 2)) { _ in [.status(.init(0, 2), [0b0000_0100])] } // block 2 only
        await device.reply(to: .init(2, 2)) { _ in [.status(.init(2, 2), [50])] }
        let caps = await resolve(device, profile: ProductProfiles.generic, sweep: [.init(2, 2), .init(1, 7), .init(31, 3)])
        #expect(caps.addresses == [.init(2, 2)])
        #expect(caps.source == .listedSweep)
        let asked = await device.writes.map(\.address)
        #expect(!asked.contains(.init(1, 7)))
        #expect(!asked.contains(.init(31, 3)))
    }

    @Test func neverQueriesFirmwareBlock() async {
        let device = ScriptedDevice()
        await device.reply(to: .init(0, 2)) { _ in [.status(.init(0, 2), [0b0000_1100])] } // blocks 2, 3
        await device.reply(to: .init(3, 1)) { _ in [.status(.init(3, 1), [1])] }
        await device.reply(to: .init(2, 2)) { _ in [.status(.init(2, 2), [50])] }
        let caps = await resolve(device, profile: ProductProfiles.generic, sweep: [.init(2, 2), .init(3, 1)])
        #expect(!(await device.writes.contains { $0.address.fblock == 3 }))
        #expect(caps.addresses == [.init(2, 2)])
    }

    @Test func unknownProductWithoutListingSweepsEverything() async {
        let device = ScriptedDevice()   // 0.2 → unsupported
        await device.reply(to: .init(2, 2)) { _ in [.status(.init(2, 2), [50])] }
        let caps = await resolve(device, profile: ProductProfiles.generic, sweep: [.init(2, 2), .init(1, 7)])
        #expect(caps.addresses == [.init(2, 2)])
        #expect(caps.source == .sweep)
    }

    @Test func sweepCountsFunctionsThatRejectAPlainGet() async {
        // 4.5 needs a MAC payload and 31.1 is a START; a GET draws "invalid
        // data" / "operator not supported", which still proves they exist.
        let device = ScriptedDevice()
        await device.reply(to: .init(4, 5)) { _ in [BMAPPacket(address: .init(4, 5), op: .error, payload: [6])] }
        await device.reply(to: .init(31, 1)) { _ in [BMAPPacket(address: .init(31, 1), op: .error, payload: [5])] }
        await device.reply(to: .init(2, 3)) { _ in [BMAPPacket(address: .init(2, 3), op: .error, payload: [4])] }
        await device.reply(to: .init(9, 9)) { _ in [BMAPPacket(address: .init(9, 9), op: .error, payload: [3])] }
        let caps = await resolve(device, profile: ProductProfiles.generic,
                                 sweep: [.init(4, 5), .init(31, 1), .init(2, 3), .init(9, 9)])
        #expect(caps.addresses == [.init(4, 5), .init(31, 1)])
    }
}
