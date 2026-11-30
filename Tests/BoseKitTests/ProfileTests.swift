import BMAP
import Testing
@testable import BoseKit

@Suite struct ProfileTests {
    @Test func profileLookup() {
        let qc = ProductProfiles.profile(for: ProductIdentity(vendorID: 0x009E, productID: 0x4075))
        #expect(qc.displayName == "Bose QC Headphones")
        #expect(qc.preferredChannels == [8, 2, 9])
        #expect(qc.eqBandNames == [0: "Bass", 1: "Mid", 2: "Treble"])
        #expect(qc.quirks.contains(.sidetoneRequiresEnableByte))
    }

    @Test func unknownProductsGetGenericProfile() {
        #expect(ProductProfiles.profile(for: nil).seedCapabilities.isEmpty)
        #expect(ProductProfiles.profile(for: ProductIdentity(vendorID: 0x009E, productID: 0x1)).identity == nil)
    }

    @Test func qcSeedCoversParityAddressesButNotFirmwareUpdate() {
        let seed = ProductProfiles.qcHeadphones2023.seedCapabilities
        let expected: [FunctionAddress] = [
            .init(0, 5), .init(1, 2), .init(2, 2), .init(2, 3), .init(5, 1),
            .init(31, 1), .init(31, 3), .init(31, 6), .init(1, 7), .init(1, 10), .init(1, 11),
            .init(4, 1), .init(4, 2), .init(4, 4), .init(4, 5), .init(4, 8), .init(7, 4),
        ]
        #expect(seed == Set(expected))
        #expect(!seed.contains { $0.fblock == 3 })
    }

    @Test func qc2ProfileSeededFromProbeDump() {
        // docs/devices/probe-*.json for product 0x4083 ("Bose QC 2 HP", fw 10.12.14).
        let profile = ProductProfiles.profile(for: ProductIdentity(vendorID: 0x009E, productID: 0x4083))
        #expect(profile.identity?.productID == 0x4083)
        #expect(profile.preferredChannels.first == 2)
        let expected: Set<FunctionAddress> = [
            .init(0, 5), .init(1, 2), .init(1, 7), .init(1, 10), .init(1, 11), .init(2, 2),
            .init(4, 1), .init(4, 2), .init(4, 4), .init(4, 5), .init(4, 8), .init(5, 1),
            .init(7, 4), .init(31, 1), .init(31, 3), .init(31, 6), .init(31, 10), .init(1, 9), .init(2, 5),
            .init(1, 4),   // Auto-Off, verified against the Bose app
        ]
        #expect(profile.seedCapabilities == expected)
        #expect(!profile.seedCapabilities.contains(.init(2, 3)))   // charging: unsupported on this model
    }

    @Test func capabilitySetQueries() {
        let set = CapabilitySet(addresses: [.init(2, 2), .init(2, 3)], source: .sweep)
        #expect(set.supports(.init(2, 2)))
        #expect(!set.supports(.init(1, 7)))
        #expect(set.supportsAll([.init(2, 2), .init(2, 3)]))
        #expect(!set.supportsAll([.init(2, 2), .init(1, 7)]))
    }
}
