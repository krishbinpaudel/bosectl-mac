import BMAP
import BoseKit
import BoseSystem
import BoseTransport
import Synchronization
@testable import BoseBuddyCore

/// Scriptable stand-in for Bluetooth discovery, CoreAudio and channel opening.
final class FakeEnvironment: HeadphoneEnvironment {
    struct State {
        var paired: [PairedHeadphones]
        var audio = false
        var openCount = 0
        var openFailure: TransportError?
        var devices: [ScriptedDevice] = []
        var opened: [BluetoothAddress] = []
    }

    let state: Mutex<State>
    let model: PreviewFixtures.QCModel
    let overrides: [FunctionAddress: ScriptedDevice.Handler]
    let connectionEvents: AsyncStream<BluetoothConnectionObserver.Event>
    let wakeEvents: AsyncStream<Void>
    private let connectionSink: AsyncStream<BluetoothConnectionObserver.Event>.Continuation
    private let wakeSink: AsyncStream<Void>.Continuation
    private let audioSinks = Mutex<[AsyncStream<Void>.Continuation]>([])

    static let headphonesAddress = BluetoothAddress(string: "AC:BF:71:00:00:01")!

    init(connected: Bool = true, audio: Bool = false, paired: Bool = true,
         identity: ProductIdentity? = PreviewFixtures.qcIdentity,
         model: PreviewFixtures.QCModel = PreviewFixtures.QCModel(),
         overrides: [FunctionAddress: ScriptedDevice.Handler] = [:]) {
        self.overrides = overrides
        let headphones = PairedHeadphones(address: Self.headphonesAddress, name: "Bose QC Headphones",
                                          connected: connected, identity: identity)
        state = Mutex(State(paired: paired ? [headphones] : [], audio: audio))
        self.model = model
        (connectionEvents, connectionSink) = AsyncStream.makeStream()
        (wakeEvents, wakeSink) = AsyncStream.makeStream()
    }

    // MARK: HeadphoneEnvironment

    func pairedHeadphones() async -> [PairedHeadphones] { state.withLock { $0.paired } }

    func audioAvailable(for address: BluetoothAddress?) -> Bool { state.withLock { $0.audio } }

    func audioChanges() -> AsyncStream<Void> {
        let (stream, continuation) = AsyncStream<Void>.makeStream(bufferingPolicy: .bufferingNewest(1))
        audioSinks.withLock { $0.append(continuation) }
        return stream
    }

    func waitForAudio(available: Bool, for address: BluetoothAddress?, deadline: Duration) async -> Bool {
        let clock = ContinuousClock()
        let end = clock.now + deadline
        while clock.now < end {
            if audioAvailable(for: address) == available { return available }
            try? await clock.sleep(for: .milliseconds(10))
        }
        return audioAvailable(for: address)
    }

    func openChannel(for headphones: PairedHeadphones, profile: ProductProfile) async throws(TransportError) -> any ByteChannel {
        let failure = state.withLock { state -> TransportError? in
            state.openCount += 1
            state.opened.append(headphones.address)
            return state.openFailure
        }
        if let failure { throw failure }
        let device = PreviewFixtures.qcHeadphones(model: model, overrides: overrides)
        state.withLock { $0.devices.append(device) }
        return device
    }

    // MARK: Test controls

    var openCount: Int { state.withLock { $0.openCount } }
    var lastDevice: ScriptedDevice? { state.withLock { $0.devices.last } }

    func setConnected(_ connected: Bool) {
        state.withLock { $0.paired = $0.paired.map { var h = $0; h.connected = connected; return h } }
    }

    func setAudio(_ audio: Bool) {
        state.withLock { $0.audio = audio }
        audioSinks.withLock { $0.forEach { $0.yield() } }
    }

    /// Pairs a second set of headphones (same scripted device model).
    func addHeadphones(_ address: BluetoothAddress, name: String, connected: Bool) {
        let headphones = PairedHeadphones(address: address, name: name, connected: connected,
                                          identity: PreviewFixtures.qcIdentity)
        state.withLock { $0.paired.append(headphones) }
    }

    /// Addresses passed to `openChannel`, in order.
    var openedAddresses: [BluetoothAddress] { state.withLock { $0.opened } }

    func failOpens(with error: TransportError?) { state.withLock { $0.openFailure = error } }
    func emit(_ event: BluetoothConnectionObserver.Event) { connectionSink.yield(event) }
    func wake() { wakeSink.yield() }
}

/// Polls a main-actor condition (tests only) until it holds or times out.
@MainActor
func eventually(timeout: Duration = .seconds(3), _ condition: @MainActor () -> Bool) async -> Bool {
    let clock = ContinuousClock()
    let end = clock.now + timeout
    while clock.now < end {
        if condition() { return true }
        try? await clock.sleep(for: .milliseconds(10))
    }
    return condition()
}
