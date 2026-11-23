import BMAP
import BoseKit
import BoseSystem
import BoseTransport

/// Everything the app layer needs from macOS, behind one seam so the
/// connection rules and app logic can be tested without hardware.
public protocol HeadphoneEnvironment: Sendable {
    func pairedHeadphones() async -> [PairedHeadphones]
    /// Single consumer (the coordinator).
    var connectionEvents: AsyncStream<BluetoothConnectionObserver.Event> { get }
    /// Single consumer (the coordinator). Yields after the Mac wakes.
    var wakeEvents: AsyncStream<Void> { get }
    func audioAvailable(for address: BluetoothAddress?) -> Bool
    func audioChanges() -> AsyncStream<Void>
    func waitForAudio(available: Bool, for address: BluetoothAddress?, deadline: Duration) async -> Bool
    func openChannel(for headphones: PairedHeadphones, profile: ProductProfile) async throws(TransportError) -> any ByteChannel
}
