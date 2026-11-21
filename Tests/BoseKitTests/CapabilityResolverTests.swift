import BMAP
import BoseTransport
import Testing
@testable import BoseKit

private func resolve(_ device: ScriptedDevice, profile: ProductProfile,
                     sweep: Set<FunctionAddress> = [], trustListing: Bool = true) async -> CapabilitySet {
    let correlator = RequestCorrelator(channel: device)
    await correlator.start()
    return await CapabilityResolver.resolve(correlator: correlator, profile: profile,
                                            knownProduct: profile.identity != nil,
                                            sweepAddresses: sweep, trustListing: trustListing)
}

@Suite struct CapabilityResolverTests {
    let qc = ProductProfiles.qcHeadphones2023

    @Test func listingDecodesLittleEndianBitmask() throws {
        #expect(try FunctionBlockListing.decode([0b0000_0101, 0, 0b0010_0000]) == [0, 2, 21])
        #expect(try FunctionBlockListing.decode([]) == [])
    }

    @Test func knownProductUsesSeedWhenListingFails() async {
        let device = ScriptedDevice() // 0.2 → unsupportedFunction
        let caps = await resolve(device, profile: qc)
        #expect(caps.addresses == qc.seedCapabilities)
        #expect(caps.source == .seed)
    }

    @Test func knownProductAddsDiscovered() async {
        let device = ScriptedDevice()
        await device.reply(to: .init(0, 2)) { _ in [.status(.init(0, 2), [0, 0, 0b0010_0000])] }
        await device.reply(to: .init(21, 1)) { _ in [.status(.init(21, 1), [0b0010_0000])] }
        let caps = await resolve(device, profile: qc)
        #expect(caps.supports(.init(21, 5)))
        #expect(caps.addresses.isSuperset(of: qc.seedCapabilities))
        #expect(caps.source == .seedPlusDiscovered)
    }

    @Test func neverQueriesFirmwareBlock() async {
        let device = ScriptedDevice()
        await device.reply(to: .init(0, 2)) { _ in [.status(.init(0, 2), [0b0000_1100])] } // fblocks 2, 3
        await device.reply(to: .init(2, 1)) { _ in [.status(.init(2, 1), [0b0000_0100])] }
        let caps = await resolve(device, profile: qc)
        #expect(!(await device.writes.contains { $0.address.fblock == 3 }))
        #expect(!caps.addresses.contains { $0.fblock == 3 })
        #expect(caps.supports(.init(2, 2)))
    }

    @Test func unverifiedListingIsNotQueriedByDefault() async {
        #expect(FunctionBlockListing.isVerified == false)
        let device = ScriptedDevice()
        await device.reply(to: .init(0, 2)) { _ in [.status(.init(0, 2), [0, 0, 0b0010_0000])] }
        let correlator = RequestCorrelator(channel: device)
        await correlator.start()
        let caps = await CapabilityResolver.resolve(correlator: correlator, profile: qc, knownProduct: true,
                                                    sweepAddresses: [])
        #expect(caps.addresses == qc.seedCapabilities)
        #expect(caps.source == .seed)
        #expect(await device.writes.isEmpty)
    }

    @Test func unknownProductSweepsWhenListingUnverified() async {
        let device = ScriptedDevice()
        await device.reply(to: .init(0, 2)) { _ in [.status(.init(0, 2), [0b0000_0100])] }
        await device.reply(to: .init(2, 2)) { _ in [.status(.init(2, 2), [50])] }
        let caps = await resolve(device, profile: ProductProfiles.generic, sweep: [.init(2, 2)], trustListing: false)
        #expect(caps.source == .sweep)
        #expect(caps.addresses == [.init(2, 2)])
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
                                 sweep: [.init(4, 5), .init(31, 1), .init(2, 3), .init(9, 9)], trustListing: false)
        #expect(caps.addresses == [.init(4, 5), .init(31, 1)])
    }

    @Test func unknownProductSweeps() async {
        let device = ScriptedDevice()
        await device.reply(to: .init(2, 2)) { _ in [.status(.init(2, 2), [50])] }
        let caps = await resolve(device, profile: ProductProfiles.generic,
                                 sweep: [.init(2, 2), .init(1, 7), .init(31, 3)])
        #expect(caps.addresses == [.init(2, 2)])
        #expect(caps.source == .sweep)
    }

    @Test func unknownProductWithListingUsesDiscovery() async {
        let device = ScriptedDevice()
        await device.reply(to: .init(0, 2)) { _ in [.status(.init(0, 2), [0b0000_0100])] }
        await device.reply(to: .init(2, 1)) { _ in [.status(.init(2, 1), [0b0000_0100])] }
        let caps = await resolve(device, profile: ProductProfiles.generic, sweep: [.init(1, 7)])
        #expect(caps.addresses == [.init(2, 2)])
        #expect(caps.source == .discovered)
    }
}
