import BMAP
import BoseTransport
import Testing
@testable import BoseKit

/// 1.9 captured on a 0x4083 while changing the Shortcut action in the Bose app:
/// off 0e → immersive 13 → voice assistant 01 → Spotify Tap 10.
@Suite struct ShortcutButtonTests {
    let address = FunctionAddress(1, 9)
    func payload(_ action: UInt8) -> [UInt8] { [0x80, 0x09, action, 0x00, 0x09, 0x40, 0x02, 0, 0, 0, 0] }

    private func feature() throws -> ShortcutButton {
        try #require(ShortcutButton.make(capabilities: .init(addresses: [.init(1, 9)], source: .seed),
                                         profile: ProductProfiles.qc2Headphones))
    }

    @Test func decodesCapturedActions() throws {
        #expect(try ShortcutButton.decode(.status(address, payload(0x0e))).action == .off)
        #expect(try ShortcutButton.decode(.status(address, payload(0x13))).action == .immersiveAudio)
        #expect(try ShortcutButton.decode(.status(address, payload(0x01))).action == .voiceAssistant)
        #expect(try ShortcutButton.decode(.status(address, payload(0x10))).action == .spotifyTap)
    }

    @Test func unknownActionIsKeptNotGuessed() throws {
        #expect(try ShortcutButton.decode(.status(address, payload(0x22))).action == .other(0x22))
    }

    @Test func shortPayloadIsMalformed() {
        #expect(throws: DecodeError.self) { try ShortcutButton.decode(.status(address, [0x80, 0x09])) }
    }

    @Test func setChangesOnlyTheActionByte() async throws {
        let device = ScriptedDevice()
        let current = payload(0x10)
        await device.reply(to: address) { packet in
            [.status(.init(1, 9), packet.op == .setGet ? packet.payload : current)]
        }
        let state = try await feature().set(.immersiveAudio, context: await makeContext(device, supporting: [address]))
        #expect(state.action == .immersiveAudio)
        #expect(await device.writes.first { $0.op == .setGet }?.payload == payload(0x13))
    }

    @Test func qc2ProfileSeedsIt() {
        #expect(ProductProfiles.qc2Headphones.seedCapabilities.contains(.init(1, 9)))
    }
}
