import BMAP
import BoseKit
import BoseSystem
import BoseTransport
import Synchronization

/// A `HeadphoneEnvironment` backed by `PreviewFixtures`: a fully working
/// pretend QC Headphones, for SwiftUI previews and `--snapshot`.
public final class PreviewHeadphoneEnvironment: HeadphoneEnvironment {
    public static let headphonesAddress = BluetoothAddress(string: "AC:BF:71:00:00:01")!

    public let connectionEvents = AsyncStream<BluetoothConnectionObserver.Event> { _ in }
    public let wakeEvents = AsyncStream<Void> { _ in }
    private let connected: Bool
    private let audio: Mutex<Bool>
    private let model = PreviewFixtures.QCModel()

    public init(connected: Bool = true, macAudio: Bool = true) {
        self.connected = connected
        audio = Mutex(macAudio)
    }

    public static let otherHeadphonesAddress = BluetoothAddress(string: "AC:BF:71:00:00:02")!

    /// The pretend headphones plus a second, disconnected pair, so previews
    /// show the headphones picker.
    public func pairedHeadphones() async -> [PairedHeadphones] {
        [PairedHeadphones(address: Self.headphonesAddress, name: "Bose QC Headphones",
                          connected: connected, identity: PreviewFixtures.qc2Identity),
         PairedHeadphones(address: Self.otherHeadphonesAddress, name: "Bose QC Earbuds",
                          connected: false, identity: nil)]
    }

    public func audioAvailable(for address: BluetoothAddress?) -> Bool {
        address != Self.otherHeadphonesAddress && connected && audio.withLock { $0 }
    }
    public func audioChanges() -> AsyncStream<Void> { AsyncStream { _ in } }

    public func waitForAudio(available: Bool, for address: BluetoothAddress?, deadline: Duration) async -> Bool {
        audio.withLock { $0 = available }
        return available
    }

    public func openChannel(for headphones: PairedHeadphones,
                            profile: ProductProfile) async throws(TransportError) -> any ByteChannel {
        guard connected else { throw .openFailed(.notConnected) }
        return PreviewFixtures.qcHeadphones(model: model)
    }
}

public extension AppModel {
    /// A model wired to the preview environment. Call `coordinator.start()`
    /// to bring the pretend headphones online.
    static func preview(preferences: Preferences = Preferences(), connected: Bool = true) -> AppModel {
        let environment = PreviewHeadphoneEnvironment(connected: connected)
        let coordinator = ConnectionCoordinator(environment: environment, preferences: preferences)
        return AppModel(preferences: preferences, coordinator: coordinator, environment: environment)
    }
}
