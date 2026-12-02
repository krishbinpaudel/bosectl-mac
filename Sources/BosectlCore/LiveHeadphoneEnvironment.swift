import AppKit
import BMAP
import BoseKit
import BoseSystem
import BoseTransport

/// The real macOS environment: IOBluetooth, CoreAudio, workspace wake events.
public final class LiveHeadphoneEnvironment: HeadphoneEnvironment {
    public let connectionEvents: AsyncStream<BluetoothConnectionObserver.Event>
    public let wakeEvents: AsyncStream<Void>
    private let audio = AudioRouteObserver()
    // Kept alive for the life of the environment; it feeds `connectionEvents`.
    private let observer: BluetoothConnectionObserver
    // Token only; never read after init. Retained so the observation lives as long as we do.
    private nonisolated(unsafe) let wakeObserver: NSObjectProtocol

    @MainActor
    public init() {
        observer = BluetoothConnectionObserver()
        connectionEvents = observer.events
        let (wake, wakeSink) = AsyncStream<Void>.makeStream()
        wakeEvents = wake
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { _ in wakeSink.yield() }
    }

    public func pairedHeadphones() async -> [PairedHeadphones] {
        await PairedHeadphonesLocator.find()
    }

    public func audioAvailable(for address: BluetoothAddress?) -> Bool {
        audio.isOutputAvailable(for: address)
    }

    public func audioChanges() -> AsyncStream<Void> { audio.changes() }

    public func waitForAudio(available: Bool, for address: BluetoothAddress?, deadline: Duration) async -> Bool {
        await audio.waitUntil(available: available, for: address, deadline: deadline)
    }

    public func openChannel(for headphones: PairedHeadphones,
                            profile: ProductProfile) async throws(TransportError) -> any ByteChannel {
        let label = profile.shortName ?? headphones.name
        Log.protocolFile.write("\(label) opening [\(headphones.identity.map(String.init(describing:)) ?? "no Device ID"), "
                               + "profile \(profile.displayName)]")
        let channel = try await RFCOMMByteChannel.open(address: headphones.address,
                                                       preferredChannels: profile.preferredChannels)
        Log.protocolFile.write("\(label) open on RFCOMM channel \(channel.channelID)")
        return TracingByteChannel(channel, label: label, sink: Log.protocolFile)
    }
}
