import BMAP
import BoseTransport
import Synchronization

/// Scripted devices with realistic behaviour, for tests, SwiftUI previews and
/// `--snapshot`. Writes change state, so the UI can be exercised end to end.
public enum PreviewFixtures {
    public static let qcIdentity = ProductIdentity(vendorID: ProductIdentity.boseVendorID, productID: 0x4075)
    public static let qc2Identity = ProductIdentity(vendorID: ProductIdentity.boseVendorID, productID: 0x4083)

    public static let thisMac = BluetoothAddress(string: "50:ED:3C:07:78:DE")!
    public static let iPhone = BluetoothAddress(string: "04:2E:C1:4E:77:3D")!
    public static let iPad = BluetoothAddress(string: "60:F5:49:25:AC:E1")!
    public static let unnamed = BluetoothAddress(string: "00:16:A4:D0:41:BE")!

    /// Mutable device state behind the scripted handlers.
    public struct QCState: Sendable {
        public struct PeerEntry: Sendable {
            public var name: String
            public var connected: Bool
            public var local: Bool
        }

        public var name = "Bose QC Headphones"
        public var firmware = "1.0.6-80+f5f219b"
        public var battery: UInt8 = 30
        public var charging = false
        public var modes: [(index: UInt8, name: String, cnc: UInt8)] = [(0, "Quiet", 0), (1, "Aware", 10)]
        public var currentMode: UInt8 = 0
        /// 31.10: [level, 0, immersive, 0, cancelling on].
        public var liveSettings: [UInt8] = [0x00, 0, 0, 0, 1]
        public var shortcutAction: UInt8 = 0x13
        public var eq: [Int8] = [0, 0, 0]
        public var multipoint = true
        public var sidetone: UInt8 = 0
        /// 1.4, minutes; 0 is never.
        public var autoOff: UInt16 = 0
        public var source: BluetoothAddress? = PreviewFixtures.iPhone
        public var peerOrder: [BluetoothAddress] = [thisMac, iPhone, unnamed, iPad]
        public var peers: [BluetoothAddress: PeerEntry] = [
            thisMac: PeerEntry(name: "MacBook Air", connected: false, local: true),
            iPhone: PeerEntry(name: "Anmol iPhone", connected: true, local: false),
            unnamed: PeerEntry(name: "", connected: false, local: false),
            iPad: PeerEntry(name: "aPad", connected: false, local: false),
        ]

        public init() {}
    }

    /// Shared, lockable fixture state.
    public final class QCModel: Sendable {
        private let state: Mutex<QCState>
        public init(_ initial: QCState = QCState()) { state = Mutex(initial) }
        public func read<T>(_ body: (QCState) -> T) -> T { state.withLock { body($0) } }
        public func update(_ body: (inout QCState) -> Void) { state.withLock { body(&$0) } }
    }

    /// A Bose QC Headphones (2023) look-alike. `overrides` replace individual
    /// handlers, e.g. to make one function fail.
    public static func qcHeadphones(model: QCModel = QCModel(),
                                    overrides: [FunctionAddress: ScriptedDevice.Handler] = [:]) -> ScriptedDevice {
        var handlers: [FunctionAddress: ScriptedDevice.Handler] = [
            .init(0, 5): { _ in [.status(.init(0, 5), Array(model.read(\.firmware).utf8))] },
            .init(1, 2): { packet in
                if packet.op == .setGet { model.update { $0.name = String(decoding: packet.payload, as: UTF8.self) } }
                return [.status(.init(1, 2), [0] + Array(model.read(\.name).utf8) + [0])]
            },
            .init(2, 2): { _ in [.status(.init(2, 2), [model.read(\.battery)])] },
            .init(2, 3): { _ in [.status(.init(2, 3), [model.read(\.charging) ? 1 : 0])] },
            .init(2, 5): { _ in [.status(.init(2, 5), [model.read(\.charging) ? 1 : 0])] },
            .init(5, 1): { _ in
                let source = model.read(\.source)
                return [.status(.init(5, 1), [0, 0, source == nil ? 0 : 1] + (source?.bytes ?? []))]
            },
            .init(31, 1): { _ in
                model.read(\.modes).map { mode in
                    var record = [UInt8](repeating: 0, count: 48)
                    record[0] = mode.index
                    for (offset, byte) in mode.name.utf8.prefix(32).enumerated() { record[6 + offset] = byte }
                    record[38] = mode.cnc
                    return .status(.init(31, 6), record)
                } + [BMAPPacket(address: .init(31, 1), op: .result)]
            },
            .init(1, 9): { packet in
                if packet.op == .setGet, packet.payload.count >= 3 { model.update { $0.shortcutAction = packet.payload[2] } }
                return [.status(.init(1, 9), [0x80, 0x09, model.read(\.shortcutAction), 0x00, 0x09, 0x40, 0x02, 0, 0, 0, 0])]
            },
            .init(31, 10): { packet in
                if packet.op == .setGet, packet.payload.count >= 5 {
                    // Like the device: live settings changed, so no saved mode matches.
                    model.update { $0.liveSettings = packet.payload; $0.currentMode = 0xFF }
                }
                return [.status(.init(31, 10), model.read(\.liveSettings))]
            },
            .init(31, 3): { packet in
                if packet.op == .start, let index = packet.payload.first {
                    model.update { state in
                        state.currentMode = index
                        let preset = state.modes.first { $0.index == index }
                        state.liveSettings = [preset?.cnc ?? 0, 0, 0, 0, 1]
                    }
                    return [BMAPPacket(address: .init(31, 3), op: .result)]
                }
                return [.status(.init(31, 3), [model.read(\.currentMode)])]
            },
            .init(1, 7): { packet in
                if packet.op == .setGet, packet.payload.count == 2, Int(packet.payload[1]) < 3 {
                    model.update { $0.eq[Int(packet.payload[1])] = Int8(bitPattern: packet.payload[0]) }
                }
                let eq = model.read(\.eq)
                let bytes = eq.enumerated().flatMap { band, value in
                    [UInt8(bitPattern: -10), 10, UInt8(bitPattern: value), UInt8(band)]
                }
                return [.status(.init(1, 7), bytes)]
            },
            .init(1, 10): { packet in
                if packet.op == .setGet, let on = packet.payload.first { model.update { $0.multipoint = on != 0 } }
                return [.status(.init(1, 10), [model.read(\.multipoint) ? 0x07 : 0x06])]
            },
            .init(1, 11): { packet in
                if packet.op == .setGet, packet.payload.count == 2 { model.update { $0.sidetone = packet.payload[1] } }
                let level = model.read(\.sidetone)
                return [.status(.init(1, 11), [level > 0 ? 1 : 0, level])]
            },
            .init(1, 4): { packet in
                if packet.op == .setGet, packet.payload.count >= 2 {
                    model.update { $0.autoOff = UInt16(packet.payload[0]) | UInt16(packet.payload[1]) << 8 }
                }
                let minutes = model.read(\.autoOff)
                return [.status(.init(1, 4), [UInt8(minutes & 0xFF), UInt8(minutes >> 8), 0])]
            },
            .init(4, 4): { _ in
                let order = model.read(\.peerOrder)
                return [.status(.init(4, 4), [UInt8(order.count)] + order.flatMap(\.bytes))]
            },
            .init(4, 5): { packet in
                guard let address = BluetoothAddress(bytes: packet.payload),
                      let peer = model.read({ $0.peers[address] }) else {
                    return [BMAPPacket(address: .init(4, 5), op: .error, payload: [11])]
                }
                var flags: UInt8 = 0
                if peer.connected { flags |= 0x01 }
                if peer.local { flags |= 0x02 }
                return [.status(.init(4, 5), address.bytes + [flags, 0, 0] + Array(peer.name.utf8) + [0])]
            },
            .init(4, 1): { packet in
                if packet.op == .get { return [.status(.init(4, 1), [0, 0, 3])] }
                guard let address = BluetoothAddress(bytes: Array(packet.payload.dropFirst())) else { return [] }
                model.update { $0.peers[address]?.connected = true }
                return [BMAPPacket(address: .init(4, 1), op: .result)]
            },
            .init(4, 2): { packet in
                if packet.op == .get { return [BMAPPacket(address: .init(4, 2), op: .error, payload: [5])] }
                guard let address = BluetoothAddress(bytes: packet.payload) else { return [] }
                model.update { $0.peers[address]?.connected = false }
                return []
            },
            .init(31, 6): { _ in [BMAPPacket(address: .init(31, 6), op: .error, payload: [6])] },
            .init(4, 8): { _ in [BMAPPacket(address: .init(4, 8), op: .result)] },
            .init(7, 4): { packet in packet.op == .get ? [.status(.init(7, 4), [1])] : [] },
        ]
        handlers.merge(overrides) { _, override in override }
        return ScriptedDevice(handlers: handlers)
    }
}
