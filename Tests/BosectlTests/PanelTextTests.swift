import BMAP
import BoseKit
import Testing
@testable import BosectlCore

@Suite struct PanelTextTests {
    let mac = Peer(address: BluetoothAddress(string: "AC:07:75:1A:17:85")!, name: "annapurna", connected: true, isLocal: true, isBoseProduct: false)
    let phone = Peer(address: BluetoothAddress(string: "44:A1:0E:BD:52:12")!, name: "iPhone", connected: true, isLocal: false, isBoseProduct: false)
    let pad = Peer(address: BluetoothAddress(string: "60:F5:49:25:AC:E1")!, name: "iPad", connected: false, isLocal: false, isBoseProduct: false)

    @Test func autoOffChoicesReadLikeTheBoseApp() {
        #expect(AutoOff.choices.map(PanelText.autoOff) == ["Never", "5 Minutes", "20 Minutes", "40 Minutes",
                                                            "1 Hour", "3 Hours"])
        #expect(PanelText.autoOff(90) == "90 Minutes")
    }

    @Test func subtitleNamesWhatIsPlaying() {
        #expect(PanelText.subtitle(attached: true, playing: mac, connectedCount: 2) == "Playing from This Mac")
        #expect(PanelText.subtitle(attached: true, playing: phone, connectedCount: 2) == "Playing from iPhone")
        #expect(PanelText.subtitle(attached: true, playing: nil, connectedCount: 1) == "Connected")
        #expect(PanelText.subtitle(attached: false, playing: nil, connectedCount: 0) == "Not Connected")
    }

    @Test func disconnectedDevicesAreHiddenByDefault() {
        let list = PanelText.visiblePeers([mac, phone, pad], showDisconnected: false, showUnnamed: false)
        #expect(list.shown == [mac, phone])
        #expect(list.hiddenCount == 1)
    }

    @Test func disconnectedDevicesShowWhenAsked() {
        let list = PanelText.visiblePeers([mac, phone, pad], showDisconnected: true, showUnnamed: false)
        #expect(list.shown == [mac, phone, pad])
        #expect(list.hiddenCount == 0)
    }

    @Test func thisMacStaysVisibleWithoutAudio() {
        let idleMac = Peer(address: mac.address, name: mac.name, connected: false, isLocal: true, isBoseProduct: false)
        #expect(PanelText.visiblePeers([idleMac], showDisconnected: false, showUnnamed: false).shown == [idleMac])
    }

    @Test func unnamedDisconnectedDevicesNeedTheirOwnSetting() {
        let unnamed = Peer(address: BluetoothAddress(string: "11:22:33:44:55:66")!, name: nil, connected: false,
                           isLocal: false, isBoseProduct: false)
        #expect(PanelText.visiblePeers([unnamed], showDisconnected: true, showUnnamed: false).shown.isEmpty)
        #expect(PanelText.visiblePeers([unnamed], showDisconnected: true, showUnnamed: true).shown == [unnamed])
    }

    @Test func rowActionSaysWhatAClickDoes() {
        #expect(PanelText.rowAction(for: phone, holdsAudio: false) == "Connect")
        #expect(PanelText.rowAction(for: phone, holdsAudio: true) == "Disconnect")
        #expect(PanelText.rowAction(for: mac, holdsAudio: false) == "Use for Audio")
    }

    @Test func headphonesMenuMarksUnavailableOnes() {
        #expect(PanelText.headphonesMenuItem(name: "Bosekrish", available: true) == "Bosekrish")
        #expect(PanelText.headphonesMenuItem(name: "Earbuds", available: false) == "Earbuds — Not Connected")
    }

    @Test func rowStatusDistinguishesAudioFromConnected() {
        #expect(PanelText.rowStatus(for: mac, holdsAudio: true, isPlaying: true) == "Playing")
        #expect(PanelText.rowStatus(for: mac, holdsAudio: false, isPlaying: false) == "Control only")
        #expect(PanelText.rowStatus(for: phone, holdsAudio: true, isPlaying: false) == "Connected")
        #expect(PanelText.rowStatus(for: pad, holdsAudio: false, isPlaying: false) == nil)
    }

    @Test func rowTitleCallsTheLocalPeerThisMac() {
        #expect(PanelText.rowTitle(for: mac) == "This Mac")
        #expect(PanelText.rowTitle(for: phone) == "iPhone")
    }

    @Test func modeSymbolsByNameThenCancellation() {
        #expect(PanelText.symbol(for: .init(index: 0, name: "Quiet", cncLevel: 0)) == "person.and.background.dotted")
        #expect(PanelText.symbol(for: .init(index: 1, name: "Aware", cncLevel: 10)) == "person.wave.2.fill")
        #expect(PanelText.symbol(for: .init(index: 2, name: "Immersion", cncLevel: 0)) == "person.spatialaudio.fill")
        #expect(PanelText.symbol(for: .init(index: 3, name: "Cinema", cncLevel: 0)) == "film.fill")
        #expect(PanelText.symbol(for: .init(index: 4, name: "Commute", cncLevel: 0)) == "waveform.slash")
        #expect(PanelText.symbol(for: .init(index: 5, name: "Street", cncLevel: 6)) == "ear.fill")
    }

    @Test func shortcutActionTitles() {
        #expect(PanelText.title(for: ShortcutButton.Action.immersiveAudio) == "Immersive Audio")
        #expect(PanelText.title(for: ShortcutButton.Action.voiceAssistant) == "Voice Assistant")
        #expect(PanelText.title(for: ShortcutButton.Action.spotifyTap) == "Spotify Tap")
        #expect(PanelText.title(for: ShortcutButton.Action.off) == "Off")
        #expect(PanelText.title(for: ShortcutButton.Action.other(0x22)) == "Other (0x22)")
    }
}
