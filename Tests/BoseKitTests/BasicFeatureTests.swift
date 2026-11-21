import BMAP
import BoseTransport
import Testing
@testable import BoseKit

private let qc = ProductProfiles.qcHeadphones2023

private func caps(_ addresses: Set<FunctionAddress>) -> CapabilitySet {
    CapabilitySet(addresses: addresses, source: .seed)
}

@Suite struct ProductInfoTests {
    @Test func productInfoTrimsName() async throws {
        let device = ScriptedDevice()
        await device.reply(to: .init(1, 2)) { _ in [.status(.init(1, 2), [0x01, 0x51, 0x43, 0x00, 0x58])] }
        await device.reply(to: .init(0, 5)) { _ in [.status(.init(0, 5), Array("1.0.6\n".utf8))] }
        let addresses: Set<FunctionAddress> = [.init(1, 2), .init(0, 5)]
        let feature = try #require(ProductInfo.make(capabilities: caps(addresses), profile: qc))
        let state = try await feature.load(await makeContext(device, supporting: addresses))
        #expect(state == ProductInfo.State(name: "QC", firmware: "1.0.6"))
    }

    @Test func nameSkipsLeadingHeaderByte() async throws {
        // Captured from a 0x4083: 1.2 → 00 "Bosekrish".
        let device = ScriptedDevice()
        await device.reply(to: .init(1, 2)) { _ in [.status(.init(1, 2), [0x00] + Array("Bosekrish".utf8))] }
        let feature = try #require(ProductInfo.make(capabilities: caps([.init(1, 2)]), profile: qc))
        let state = try await feature.load(await makeContext(device, supporting: [.init(1, 2)]))
        #expect(state.name == "Bosekrish")
    }

    @Test func fallsBackToProfileNameWhenEmpty() async throws {
        let device = ScriptedDevice()
        await device.reply(to: .init(1, 2)) { _ in [.status(.init(1, 2), [0x00])] }
        let feature = try #require(ProductInfo.make(capabilities: caps([.init(1, 2)]), profile: qc))
        let state = try await feature.load(await makeContext(device, supporting: [.init(1, 2)]))
        #expect(state == ProductInfo.State(name: "Bose QC Headphones", firmware: ""))
    }
}

@Suite struct RenameTests {
    @Test func renameWritesTheNameAndKeepsFirmware() async throws {
        let device = ScriptedDevice()
        await device.reply(to: .init(1, 2)) { packet in [.status(.init(1, 2), [0x00] + packet.payload)] }
        let feature = try #require(ProductInfo.make(capabilities: caps([.init(1, 2)]), profile: qc))
        let before = ProductInfo.State(name: "Bosekrish", firmware: "1.0.6")
        let after = try await feature.rename(to: "  Krish’s QC  ", from: before,
                                             context: await makeContext(device, supporting: [.init(1, 2)]))
        #expect(await device.writes.first { $0.op == .setGet }?.payload == Array("Krish’s QC".utf8))
        #expect(after == ProductInfo.State(name: "Krish’s QC", firmware: "1.0.6"))
    }

    @Test func blankNamesAreRejected() {
        #expect(ProductInfo.encodedName("   ") == nil)
        #expect(ProductInfo.encodedName("") == nil)
    }

    @Test func longNamesAreCutOnACharacterBoundary() throws {
        // 15 two-byte characters = 30 bytes; one more would pass the limit.
        let name = String(repeating: "é", count: 20)
        let bytes = try #require(ProductInfo.encodedName(name))
        #expect(bytes.count <= ProductInfo.maxNameBytes)
        #expect(String(bytes: bytes, encoding: .utf8) == String(repeating: "é", count: 15))
    }

    @Test func renameNeedsTheNameFunction() {
        let feature = ProductInfo.make(capabilities: caps([.init(0, 5)]), profile: qc)
        #expect(feature?.canRename == false)
    }
}

@Suite struct BatteryTests {
    @Test func requiresBatteryLevel() {
        #expect(Battery.make(capabilities: caps([.init(2, 3)]), profile: qc) == nil)
    }

    @Test func batteryDecodes() async throws {
        let device = ScriptedDevice()
        await device.reply(to: .init(2, 2)) { _ in [.status(.init(2, 2), [77])] }
        await device.reply(to: .init(2, 3)) { _ in [.status(.init(2, 3), [1])] }
        let addresses: Set<FunctionAddress> = [.init(2, 2), .init(2, 3)]
        let feature = try #require(Battery.make(capabilities: caps(addresses), profile: qc))
        let state = try await feature.load(await makeContext(device, supporting: addresses))
        #expect(state == Battery.State(percent: 77, charging: true))
    }

    @Test func batteryWithoutChargingAddress() async throws {
        let device = ScriptedDevice()
        await device.reply(to: .init(2, 2)) { _ in [.status(.init(2, 2), [40])] }
        let feature = try #require(Battery.make(capabilities: caps([.init(2, 2)]), profile: qc))
        let state = try await feature.load(await makeContext(device, supporting: [.init(2, 2)]))
        #expect(state == Battery.State(percent: 40, charging: false))
        #expect(await device.writes.map(\.address) == [.init(2, 2)])
    }

    @Test func batteryClampsOutOfRange() async throws {
        let device = ScriptedDevice()
        await device.reply(to: .init(2, 2)) { _ in [.status(.init(2, 2), [0xFF])] }
        let feature = try #require(Battery.make(capabilities: caps([.init(2, 2)]), profile: qc))
        let state = try await feature.load(await makeContext(device, supporting: [.init(2, 2)]))
        #expect(state.percent == 100)
    }

    @Test func batteryEmptyPayloadIsMalformed() async throws {
        let device = ScriptedDevice()
        await device.reply(to: .init(2, 2)) { _ in [.status(.init(2, 2), [])] }
        let feature = try #require(Battery.make(capabilities: caps([.init(2, 2)]), profile: qc))
        let context = await makeContext(device, supporting: [.init(2, 2)])
        await #expect(throws: TransportError.self) { try await feature.load(context) }
    }

    @Test func qc2ReadsChargingFrom2_5() async throws {
        // Captured on a 0x4083: 2.3 is unsupported; 2.5 reads 01 while charging, 00 otherwise.
        let device = ScriptedDevice()
        await device.reply(to: .init(2, 2)) { _ in [.status(.init(2, 2), [0x28, 0xFF, 0xFF, 0x00])] }
        await device.reply(to: .init(2, 5)) { _ in [.status(.init(2, 5), [0x01])] }
        let addresses: Set<FunctionAddress> = [.init(2, 2), .init(2, 5)]
        let feature = try #require(Battery.make(capabilities: caps(addresses), profile: ProductProfiles.qc2Headphones))
        let state = try await feature.load(await makeContext(device, supporting: addresses))
        #expect(state == Battery.State(percent: 40, charging: true))
        #expect(!(await device.writes.contains { $0.address == .init(2, 3) }))
        #expect(feature.notificationAddresses == [.init(2, 2), .init(2, 5)])
    }

    @Test func unknownProductUsesWhicheverChargingAddressItHas() throws {
        // A product without a profile is swept; it may report charging on 2.5 like the QC 2.
        let feature = try #require(Battery.make(capabilities: caps([.init(2, 2), .init(2, 5)]),
                                                profile: ProductProfiles.generic))
        #expect(feature.notificationAddresses == [.init(2, 2), .init(2, 5)])
    }

    @Test func chargingAddressComesFromTheProfile() {
        #expect(ProductProfiles.qcHeadphones2023.chargingAddress == .init(2, 3))
        #expect(ProductProfiles.qc2Headphones.chargingAddress == .init(2, 5))
        #expect(ProductProfiles.qc2Headphones.seedCapabilities.contains(.init(2, 5)))
    }

    @Test func batteryRefreshesQuicklyWhileWatching() throws {
        let feature = try #require(Battery.make(capabilities: caps([.init(2, 2)]), profile: qc))
        #expect(feature.refreshPolicy == .periodic(.seconds(15)))
    }

    @Test func batteryNotificationUpdates() throws {
        let feature = try #require(Battery.make(capabilities: caps([.init(2, 2), .init(2, 3)]), profile: qc))
        let state = Battery.State(percent: 80, charging: false)
        #expect(feature.reduce(state, notification: .status(.init(2, 2), [50])) == .init(percent: 50, charging: false))
        #expect(feature.reduce(state, notification: .status(.init(2, 3), [1])) == .init(percent: 80, charging: true))
        #expect(feature.notificationAddresses == [.init(2, 2), .init(2, 3)])
    }
}

@Suite struct AudioSourceTests {
    @Test func sourceDecodesBluetoothMAC() async throws {
        let device = ScriptedDevice()
        await device.reply(to: .init(5, 1)) { _ in
            [.status(.init(5, 1), [0, 0, 1, 0x04, 0x2E, 0xC1, 0x4E, 0x77, 0x3D])]
        }
        let feature = try #require(AudioSource.make(capabilities: caps([.init(5, 1)]), profile: qc))
        let state = try await feature.load(await makeContext(device, supporting: [.init(5, 1)]))
        #expect(state.kind == .bluetooth)
        #expect(state.activeAddress?.description == "04:2E:C1:4E:77:3D")
    }

    @Test func sourceShortPayloadIsNone() async throws {
        let device = ScriptedDevice()
        await device.reply(to: .init(5, 1)) { _ in [.status(.init(5, 1), [0, 0])] }
        let feature = try #require(AudioSource.make(capabilities: caps([.init(5, 1)]), profile: qc))
        let state = try await feature.load(await makeContext(device, supporting: [.init(5, 1)]))
        #expect(state == AudioSource.State(kind: .none, activeAddress: nil))
    }

    @Test func auxSourceHasNoAddress() throws {
        let feature = try #require(AudioSource.make(capabilities: caps([.init(5, 1)]), profile: qc))
        let decoded = feature.reduce(.init(kind: .none, activeAddress: nil),
                                     notification: .status(.init(5, 1), [0, 0, 2, 1, 2, 3, 4, 5, 6]))
        #expect(decoded == .init(kind: .auxiliary, activeAddress: nil))
    }
}
