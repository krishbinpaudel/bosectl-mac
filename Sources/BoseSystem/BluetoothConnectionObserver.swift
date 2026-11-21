import BMAP
import Foundation
import IOBluetooth

/// Baseband connect / disconnect events for any Bluetooth device, so the app
/// can attach when the headphones connect instead of polling.
///
/// IOBluetooth notifications are delivered on the registering thread's run
/// loop, so registration happens on the main actor.
@MainActor
public final class BluetoothConnectionObserver: NSObject {
    public enum Event: Sendable, Equatable {
        case connected(BluetoothAddress)
        case disconnected(BluetoothAddress)
    }

    public nonisolated let events: AsyncStream<Event>
    private let sink: AsyncStream<Event>.Continuation
    private var connectRegistration: IOBluetoothUserNotification?
    private var disconnectRegistrations: [BluetoothAddress: IOBluetoothUserNotification] = [:]

    public override init() {
        (events, sink) = AsyncStream.makeStream()
        super.init()
        connectRegistration = IOBluetoothDevice.register(forConnectNotifications: self,
                                                         selector: #selector(deviceConnected(_:device:)))
    }

    isolated deinit {
        connectRegistration?.unregister()
        disconnectRegistrations.values.forEach { $0.unregister() }
        sink.finish()
    }

    @objc private func deviceConnected(_ notification: IOBluetoothUserNotification, device: IOBluetoothDevice) {
        guard let raw = device.addressString, let address = BluetoothAddress(string: raw) else { return }
        disconnectRegistrations[address]?.unregister()
        disconnectRegistrations[address] = device.register(forDisconnectNotification: self,
                                                           selector: #selector(deviceDisconnected(_:device:)))
        sink.yield(.connected(address))
    }

    @objc private func deviceDisconnected(_ notification: IOBluetoothUserNotification, device: IOBluetoothDevice) {
        guard let raw = device.addressString, let address = BluetoothAddress(string: raw) else { return }
        disconnectRegistrations.removeValue(forKey: address)?.unregister()
        sink.yield(.disconnected(address))
    }
}
