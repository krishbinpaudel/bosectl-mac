import BMAP
import CoreAudio
import Foundation
import Synchronization

/// Reports whether macOS has the headphones as an audio output. This is the
/// ground truth for "Mac audio connected", independent of the BMAP link.
///
/// Event-driven: a CoreAudio device-list listener; no timers.
public final class AudioRouteObserver: Sendable {
    /// Delivers change ticks to every subscriber. Captured by the CoreAudio
    /// listener block, so it is its own Sendable object rather than `self`.
    private final class Fanout: Sendable {
        let subscribers = Mutex<[UUID: AsyncStream<Void>.Continuation]>([:])
        func notify() {
            for continuation in subscribers.withLock({ Array($0.values) }) { continuation.yield() }
        }
    }

    private typealias Listener = @Sendable (UInt32, UnsafePointer<AudioObjectPropertyAddress>) -> Void

    private let queue = DispatchQueue(label: "io.github.krishbinpaudel.bosectl.audio-route")
    private let fanout = Fanout()
    private let listener: Listener

    private static var devicesAddress: AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDevices,
                                   mScope: kAudioObjectPropertyScopeGlobal,
                                   mElement: kAudioObjectPropertyElementMain)
    }

    public init() {
        let fanout = self.fanout
        listener = { _, _ in fanout.notify() }
        var address = Self.devicesAddress
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, queue, listener)
    }

    deinit {
        var address = Self.devicesAddress
        AudioObjectRemovePropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, queue, listener)
    }

    /// A new stream that yields whenever the set of audio devices changes.
    public func changes() -> AsyncStream<Void> {
        let id = UUID()
        let (stream, continuation) = AsyncStream<Void>.makeStream(bufferingPolicy: .bufferingNewest(1))
        fanout.subscribers.withLock { $0[id] = continuation }
        continuation.onTermination = { [fanout] _ in
            _ = fanout.subscribers.withLock { $0.removeValue(forKey: id) }
        }
        return stream
    }

    /// True if an output device belongs to the headphones at `address`.
    /// Matches the Bluetooth address embedded in the device UID; falls back to
    /// a product-name match only when the UID carries no address.
    public func isOutputAvailable(for address: BluetoothAddress?) -> Bool {
        for device in Self.outputDevices() {
            if let address, let uid = device.uid, Self.uid(uid, matches: address) { return true }
            if Self.uidHasNoAddress(device.uid), let name = device.name?.lowercased(),
               name.contains("bose") || name.contains("quietcomfort") {
                return true
            }
        }
        return false
    }

    /// Waits (event-driven) until availability equals `available`, or the
    /// deadline passes. Returns the final availability.
    public func waitUntil(available: Bool, for address: BluetoothAddress?, deadline: Duration) async -> Bool {
        if isOutputAvailable(for: address) == available { return available }
        let stream = changes()
        let result = await withTaskGroup(of: Bool?.self) { group in
            group.addTask {
                for await _ in stream where self.isOutputAvailable(for: address) == available { return available }
                return nil
            }
            group.addTask {
                // The timeout arm of a deadline race, not a state wait.
                try? await Task.sleep(for: deadline)
                return nil
            }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first
        }
        return result ?? isOutputAvailable(for: address)
    }

    // MARK: - Matching

    static func uid(_ uid: String, matches address: BluetoothAddress) -> Bool {
        hexDigits(uid).contains(hexDigits(address.description))
    }

    private static func uidHasNoAddress(_ uid: String?) -> Bool {
        guard let uid else { return true }
        return uid.range(of: #"([0-9A-Fa-f]{2}[:-]){5}[0-9A-Fa-f]{2}"#, options: .regularExpression) == nil
    }

    private static func hexDigits(_ text: String) -> String {
        String(text.uppercased().filter(\.isHexDigit))
    }

    // MARK: - CoreAudio

    private struct OutputDevice {
        let uid: String?
        let name: String?
    }

    private static func outputDevices() -> [OutputDevice] {
        var address = devicesAddress
        var size: UInt32 = 0
        let system = AudioObjectID(kAudioObjectSystemObject)
        guard AudioObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr, size > 0 else { return [] }
        var ids = [AudioDeviceID](repeating: 0, count: Int(size) / MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(system, &address, 0, nil, &size, &ids) == noErr else { return [] }
        return ids.filter(hasOutput).map {
            OutputDevice(uid: string($0, kAudioDevicePropertyDeviceUID), name: string($0, kAudioObjectPropertyName))
        }
    }

    private static func hasOutput(_ device: AudioDeviceID) -> Bool {
        var address = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyStreams,
                                                 mScope: kAudioObjectPropertyScopeOutput,
                                                 mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        return AudioObjectGetPropertyDataSize(device, &address, 0, nil, &size) == noErr && size > 0
    }

    private static func string(_ device: AudioDeviceID, _ selector: AudioObjectPropertySelector) -> String? {
        var address = AudioObjectPropertyAddress(mSelector: selector,
                                                 mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        var value: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, &value) == noErr,
              let value else { return nil }
        return value.takeRetainedValue() as String
    }
}
