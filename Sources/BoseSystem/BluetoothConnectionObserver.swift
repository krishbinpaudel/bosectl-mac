import BMAP
import Foundation
@preconcurrency import IOBluetooth
import Synchronization

/// Baseband connect / disconnect events for any Bluetooth device, so the app
/// can attach when the headphones connect instead of polling.
///
/// Threading: on macOS 26, IOBluetooth delivers these callbacks on its own
/// coordinator queue, not the thread that registered (earlier releases used
/// the registering run loop). The callbacks are therefore nonisolated: they
/// copy the address out immediately and yield it on a thread-safe stream;
/// the only shared state, the per-device disconnect registrations, is locked.
public final class BluetoothConnectionObserver: NSObject, Sendable {
    public enum Event: Sendable, Equatable {
        case connected(BluetoothAddress)
        case disconnected(BluetoothAddress)
    }

    /// An IOBluetooth registration handle. Only ever used to unregister.
    private struct Registration: @unchecked Sendable {
        let notification: IOBluetoothUserNotification
    }

    public let events: AsyncStream<Event>
    private let sink: AsyncStream<Event>.Continuation
    private let connectRegistration = Mutex<Registration?>(nil)
    private let disconnectRegistrations = Mutex<[BluetoothAddress: Registration]>([:])

    public override init() {
        (events, sink) = AsyncStream.makeStream()
        super.init()
        let registration = IOBluetoothDevice.register(forConnectNotifications: self,
                                                      selector: #selector(deviceConnected(_:device:)))
        connectRegistration.withLock { $0 = registration.map(Registration.init) }
    }

    deinit {
        connectRegistration.withLock { $0?.notification.unregister() }
        disconnectRegistrations.withLock { $0.values.forEach { $0.notification.unregister() } }
        sink.finish()
    }

    @objc private func deviceConnected(_ notification: IOBluetoothUserNotification?, device: IOBluetoothDevice?) {
        guard let device, let raw = device.addressString, let address = BluetoothAddress(string: raw) else { return }
        let registration = device.register(forDisconnectNotification: self,
                                           selector: #selector(deviceDisconnected(_:device:)))
        disconnectRegistrations.withLock { registrations in
            registrations[address]?.notification.unregister()
            registrations[address] = registration.map(Registration.init)
        }
        sink.yield(.connected(address))
    }

    @objc private func deviceDisconnected(_ notification: IOBluetoothUserNotification?, device: IOBluetoothDevice?) {
        guard let device, let raw = device.addressString, let address = BluetoothAddress(string: raw) else { return }
        disconnectRegistrations.withLock { $0.removeValue(forKey: address)?.notification.unregister() }
        sink.yield(.disconnected(address))
    }
}
