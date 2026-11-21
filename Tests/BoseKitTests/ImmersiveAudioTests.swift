import BMAP
import BoseTransport
import Testing
@testable import BoseKit

/// 31.10 captured on a 0x4083 while changing Immersive Audio Off → Still → Motion:
/// 0a 00 00 00 01 / 0a 00 01 00 01 / 0a 00 02 00 01.
@Suite struct ImmersiveAudioTests {
    let address = FunctionAddress(31, 10)

    private func feature() throws -> ImmersiveAudio {
        try #require(ImmersiveAudio.make(capabilities: .init(addresses: [.init(31, 10)], source: .seed),
                                         profile: ProductProfiles.qc2Headphones))
    }

    @Test func decodesCapturedValues() throws {
        #expect(try ImmersiveAudio.decode(.status(address, [0x0a, 0, 0, 0, 1])) == .init(setting: .off))
        #expect(try ImmersiveAudio.decode(.status(address, [0x0a, 0, 1, 0, 1])) == .init(setting: .still))
        #expect(try ImmersiveAudio.decode(.status(address, [0x0a, 0, 2, 0, 1])) == .init(setting: .motion))
    }

    @Test func shortPayloadIsMalformed() {
        #expect(throws: DecodeError.self) { try ImmersiveAudio.decode(.status(address, [0x0a, 0])) }
    }

    @Test func setChangesOnlyTheImmersiveByte() async throws {
        let device = ScriptedDevice()
        await device.reply(to: address) { packet in
            packet.op == .setGet ? [.status(.init(31, 10), packet.payload)] : [.status(.init(31, 10), [0x07, 0x00, 0x02, 0x00, 0x01])]
        }
        let context = await makeContext(device, supporting: [address])
        let state = try await feature().set(.off, context: context)
        #expect(state.setting == .off)
        let write = await device.writes.first { $0.op == .setGet }
        #expect(write?.payload == [0x07, 0x00, 0x00, 0x00, 0x01])
    }

    @Test func requiresItsAddress() {
        #expect(ImmersiveAudio.make(capabilities: .init(addresses: [], source: .seed), profile: ProductProfiles.generic) == nil)
    }

    @Test func qc2ProfileSeedsIt() {
        #expect(ProductProfiles.qc2Headphones.seedCapabilities.contains(.init(31, 10)))
    }
}
