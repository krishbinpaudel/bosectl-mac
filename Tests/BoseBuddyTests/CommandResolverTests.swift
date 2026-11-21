import BMAP
import BoseKit
import Testing
@testable import BoseBuddyCore

@Suite struct CommandResolverTests {
    // As read from a 0x4083.
    let modes: [NoiseModes.Mode] = [
        .init(index: 0, name: "Quiet", cncLevel: 0),
        .init(index: 1, name: "Aware", cncLevel: 10),
        .init(index: 2, name: "Immersion", cncLevel: 0),
        .init(index: 3, name: "Cinema", cncLevel: 0),
    ]

    @Test func ancOffIsTheMostAwareMode() {
        for phrase in ["anc off", "ANC Off", "off", "transparency", "aware", "noise cancelling off"] {
            #expect(CommandResolver.mode(for: phrase, in: modes)?.name == "Aware", "\(phrase)")
        }
    }

    @Test func ancOnIsTheQuietestMode() {
        for phrase in ["anc on", "on", "noise cancelling", "quiet", "max"] {
            #expect(CommandResolver.mode(for: phrase, in: modes)?.name == "Quiet", "\(phrase)")
        }
    }

    @Test func modeNamesMatchCaseInsensitively() {
        #expect(CommandResolver.mode(for: "cinema", in: modes)?.index == 3)
        #expect(CommandResolver.mode(for: "Immersion mode", in: modes)?.index == 2)
        #expect(CommandResolver.mode(for: "party", in: modes) == nil)
    }

    @Test func ancStateUsesCancellationLevelNotNames() {
        let custom: [NoiseModes.Mode] = [
            .init(index: 0, name: "Commute", cncLevel: 0),
            .init(index: 1, name: "Street", cncLevel: 7),
        ]
        #expect(CommandResolver.ancMode(enabled: true, in: custom)?.name == "Commute")
        #expect(CommandResolver.ancMode(enabled: false, in: custom)?.name == "Street")
        #expect(CommandResolver.ancMode(enabled: true, in: []) == nil)
    }

    let peers = [
        Peer(address: BluetoothAddress(string: "AC:07:75:1A:17:85")!, name: "annapurna", connected: true, isLocal: true, isBoseProduct: false),
        Peer(address: BluetoothAddress(string: "44:A1:0E:BD:52:12")!, name: "Krish's iPhone", connected: false, isLocal: false, isBoseProduct: false),
        Peer(address: BluetoothAddress(string: "60:F5:49:25:AC:E1")!, name: "iPad", connected: false, isLocal: false, isBoseProduct: false),
    ]

    @Test func devicesMatchByNameThenPartially() {
        #expect(CommandResolver.peer(named: "ipad", in: peers)?.name == "iPad")
        #expect(CommandResolver.peer(named: "iphone", in: peers)?.name == "Krish's iPhone")
        #expect(CommandResolver.peer(named: "watch", in: peers) == nil)
    }

    @Test func thisMacMatchesTheLocalPeer() {
        for phrase in ["mac", "this mac", "Mac"] {
            #expect(CommandResolver.peer(named: phrase, in: peers)?.isLocal == true, "\(phrase)")
        }
    }

    @Test func exactNameBeatsPartialMatch() {
        let list = peers + [Peer(address: BluetoothAddress(string: "11:22:33:44:55:66")!, name: "iPad Pro",
                                 connected: false, isLocal: false, isBoseProduct: false)]
        #expect(CommandResolver.peer(named: "iPad", in: list)?.name == "iPad")
    }
}
