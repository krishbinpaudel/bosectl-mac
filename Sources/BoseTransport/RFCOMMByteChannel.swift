import BMAP
import Foundation
import IOBluetooth

/// A thread whose run loop hosts every IOBluetooth object in the process.
///
/// IOBluetooth delivers delegate callbacks on the run loop that created the
/// object, and its objects are not thread-safe. Confining all of them to one
/// dedicated thread makes that explicit. The run loop sleeps until there is
/// work (a performed block or a Bluetooth event): there is no polling.
final class IOBluetoothThread: @unchecked Sendable {
    static let shared = IOBluetoothThread()

    private var runLoop: CFRunLoop!

    private init() {
        let ready = DispatchSemaphore(value: 0)
        let thread = Thread { [unowned self] in
            self.runLoop = CFRunLoopGetCurrent()
            // A source that never fires keeps CFRunLoopRun from returning
            // while no Bluetooth objects are attached.
            var context = CFRunLoopSourceContext()
            context.perform = { _ in }
            let keepAlive = CFRunLoopSourceCreate(nil, 0, &context)
            CFRunLoopAddSource(self.runLoop, keepAlive, .defaultMode)
            ready.signal()
            CFRunLoopRun()
        }
        thread.name = "com.bosebuddy.iobluetooth"
        thread.qualityOfService = .userInitiated
        thread.start()
        ready.wait()
    }

    /// Runs `block` on the Bluetooth thread.
    func perform(_ block: @escaping () -> Void) {
        CFRunLoopPerformBlock(runLoop, CFRunLoopMode.defaultMode.rawValue, block)
        CFRunLoopWakeUp(runLoop)
    }

    /// Runs `block` on the Bluetooth thread after `delay`, unless cancelled.
    func schedule(after delay: Duration, _ block: @escaping () -> Void) -> CFRunLoopTimer {
        let seconds = Double(delay.components.seconds) + Double(delay.components.attoseconds) / 1e18
        let timer = CFRunLoopTimerCreateWithHandler(nil, CFAbsoluteTimeGetCurrent() + seconds, 0, 0, 0) { _ in
            block()
        }!
        CFRunLoopAddTimer(runLoop, timer, .defaultMode)
        return timer
    }
}

/// BMAP's byte transport over a classic Bluetooth RFCOMM channel.
///
/// Thread confinement: every stored `var` is read and written only on
/// `IOBluetoothThread.shared`. Public entry points hop there before touching
/// state, which is why `@unchecked Sendable` is sound here.
public final class RFCOMMByteChannel: NSObject, ByteChannel, IOBluetoothRFCOMMChannelDelegate,
                                      @unchecked Sendable {
    /// Per-channel open attempt limit.
    static let attemptTimeout: Duration = .milliseconds(2500)
    /// Pause before going through the channel list a second time. The
    /// headphones accept one control channel at a time and refuse a new one
    /// for a moment after the previous one closes (seen on 0x4083).
    static let releasePause: Duration = .seconds(1)
    /// Serial Port Profile service class.
    static let serialPortUUID: UInt16 = 0x1101

    public nonisolated let events: AsyncStream<ChannelEvent>
    public private(set) var channelID: UInt8 = 0

    private let io = IOBluetoothThread.shared
    private let sink: AsyncStream<ChannelEvent>.Continuation
    private var device: IOBluetoothDevice?
    private var channel: IOBluetoothRFCOMMChannel?
    private var openCompletion: ((IOReturn) -> Void)?
    private var isClosed = false

    private override init() {
        (events, sink) = AsyncStream.makeStream()
        super.init()
    }

    /// Opens a BMAP channel to a device the caller has evidence is connected.
    ///
    /// The caller must check first: opening a channel to a disconnected device
    /// pages it and can take it from another source. This doesn't re-check
    /// `IOBluetoothDevice.isConnected()` because that flag is unreliable on
    /// current macOS (listing paired devices resets it to false process-wide);
    /// callers combine it with CoreAudio evidence instead.
    ///
    /// Channel order: the device's advertised Serial Port channel, then
    /// `preferredChannels`, without repeats.
    public static func open(address: BluetoothAddress, preferredChannels: [UInt8],
                            timeout: Duration = .seconds(8)) async throws(TransportError) -> RFCOMMByteChannel {
        let link = RFCOMMByteChannel()
        let result: Result<UInt8, TransportError> = await withCheckedContinuation { continuation in
            link.io.perform {
                link.beginOpen(address: address, preferredChannels: preferredChannels,
                               deadline: .now + timeout) { continuation.resume(returning: $0) }
            }
        }
        link.channelID = try result.get()
        return link
    }

    public func write(_ bytes: [UInt8]) async throws(TransportError) {
        let result: Result<Void, TransportError> = await withCheckedContinuation { continuation in
            io.perform { continuation.resume(returning: self.writeOnThread(bytes)) }
        }
        try result.get()
    }

    public func close() async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            io.perform {
                self.teardown(reason: "closed locally")
                continuation.resume()
            }
        }
    }

    // MARK: - Bluetooth thread

    private func beginOpen(address: BluetoothAddress, preferredChannels: [UInt8],
                           deadline: ContinuousClock.Instant,
                           completion: @escaping (Result<UInt8, TransportError>) -> Void) {
        let addressString = address.bytes.map { String(format: "%02x", $0) }.joined(separator: "-")
        guard let device = IOBluetoothDevice(addressString: addressString) else {
            completion(.failure(.openFailed(.notPaired)))
            return
        }
        self.device = device

        var candidates: [UInt8] = []
        if let advertised = Self.advertisedSerialPortChannel(on: device) { candidates.append(advertised) }
        for channel in preferredChannels where !candidates.contains(channel) { candidates.append(channel) }

        attempt(candidates[...], all: candidates, retriesLeft: 1, device: device, deadline: deadline,
                completion: completion)
    }

    private func attempt(_ candidates: ArraySlice<UInt8>, all: [UInt8], retriesLeft: Int,
                         device: IOBluetoothDevice, deadline: ContinuousClock.Instant,
                         completion: @escaping (Result<UInt8, TransportError>) -> Void) {
        guard let candidate = candidates.first, ContinuousClock.now < deadline else {
            // Every channel refused: once, if time allows, wait for the
            // previous channel's release and go through the list again.
            if retriesLeft > 0, ContinuousClock.now + Self.releasePause < deadline {
                _ = io.schedule(after: Self.releasePause) { [weak self] in
                    self?.attempt(all[...], all: all, retriesLeft: retriesLeft - 1, device: device,
                                  deadline: deadline, completion: completion)
                }
                return
            }
            self.device = nil
            completion(.failure(.openFailed(.noControlChannel)))
            return
        }
        let rest = candidates.dropFirst()
        let next = { [weak self] in
            self?.attempt(rest, all: all, retriesLeft: retriesLeft, device: device, deadline: deadline,
                          completion: completion)
        }

        var opened: IOBluetoothRFCOMMChannel?
        let status = device.openRFCOMMChannelAsync(&opened, withChannelID: candidate, delegate: self)
        guard status == kIOReturnSuccess, let opened else {
            next()
            return
        }

        var settled = false
        let limit = min(Self.attemptTimeout, deadline - .now)
        let timer = io.schedule(after: limit) { [weak self] in
            guard let self, !settled else { return }
            settled = true
            self.openCompletion = nil
            opened.setDelegate(nil)
            _ = opened.close()
            next()
        }
        openCompletion = { [weak self] status in
            guard let self, !settled else { return }
            settled = true
            CFRunLoopTimerInvalidate(timer)
            self.openCompletion = nil
            if status == kIOReturnSuccess {
                self.channel = opened
                completion(.success(candidate))
            } else {
                opened.setDelegate(nil)
                _ = opened.close()
                next()
            }
        }
    }

    private static func advertisedSerialPortChannel(on device: IOBluetoothDevice) -> UInt8? {
        guard let uuid = IOBluetoothSDPUUID(uuid16: serialPortUUID),
              let record = device.getServiceRecord(for: uuid) else { return nil }
        var channel: BluetoothRFCOMMChannelID = 0
        guard record.getRFCOMMChannelID(&channel) == kIOReturnSuccess, channel != 0 else { return nil }
        return channel
    }

    private func writeOnThread(_ bytes: [UInt8]) -> Result<Void, TransportError> {
        guard let channel, !isClosed else { return .failure(.notOpen) }
        let mtu = max(Int(channel.getMTU()), 1)
        var offset = 0
        while offset < bytes.count {
            var chunk = Array(bytes[offset..<min(offset + mtu, bytes.count)])
            let status = chunk.withUnsafeMutableBytes { buffer in
                channel.writeSync(buffer.baseAddress, length: UInt16(buffer.count))
            }
            guard status == kIOReturnSuccess else { return .failure(.writeFailed(status)) }
            offset += chunk.count
        }
        return .success(())
    }

    private func teardown(reason: String) {
        guard !isClosed else { return }
        isClosed = true
        channel?.setDelegate(nil)
        _ = channel?.close()
        channel = nil
        device = nil
        sink.yield(.closed(reason: reason))
        sink.finish()
    }

    // MARK: - IOBluetoothRFCOMMChannelDelegate (called on the Bluetooth thread)

    public func rfcommChannelOpenComplete(_ rfcommChannel: IOBluetoothRFCOMMChannel!, status error: IOReturn) {
        openCompletion?(error)
    }

    public func rfcommChannelData(_ rfcommChannel: IOBluetoothRFCOMMChannel!,
                                  data dataPointer: UnsafeMutableRawPointer!, length dataLength: Int) {
        guard rfcommChannel === channel, dataLength > 0, let dataPointer else { return }
        let buffer = UnsafeRawBufferPointer(start: dataPointer, count: dataLength)
        sink.yield(.bytes(Array(buffer)))
    }

    public func rfcommChannelClosed(_ rfcommChannel: IOBluetoothRFCOMMChannel!) {
        guard rfcommChannel === channel else { return }
        teardown(reason: "Bluetooth connection lost")
    }
}
