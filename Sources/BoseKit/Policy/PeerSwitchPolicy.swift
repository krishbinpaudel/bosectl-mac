/// Decides what happens when the user connects a device and the headphones'
/// two audio connections may already be in use. Pure; no I/O.
public enum PeerSwitchPolicy {
    /// Headphones hold at most this many audio connections at once.
    public static let audioSlots = 2

    public struct Input: Sendable, Equatable {
        public var peers: [Peer]
        public var target: Peer
        /// macOS currently has the headphones as an audio output.
        public var macAudioActive: Bool
        /// The user asked to choose which device to drop.
        public var askUser: Bool

        public init(peers: [Peer], target: Peer, macAudioActive: Bool, askUser: Bool) {
            self.peers = peers
            self.target = target
            self.macAudioActive = macAudioActive
            self.askUser = askUser
        }
    }

    public enum Decision: Sendable, Equatable {
        case connectDirectly
        case dropThenConnect(drop: Peer)
        case askUser(candidates: [Peer])
    }

    public static func decide(_ input: Input) -> Decision {
        let holders = slotHolders(peers: input.peers, macAudioActive: input.macAudioActive)
            .filter { $0.address != input.target.address }
        guard holders.count >= audioSlots else { return .connectDirectly }
        if input.askUser { return .askUser(candidates: holders) }
        // Keep this Mac connected; drop another device when there is one.
        let victim = holders.first { !$0.isLocal } ?? holders[0]
        return .dropThenConnect(drop: victim)
    }

    /// Devices currently holding an audio connection, this Mac first.
    public static func slotHolders(peers: [Peer], macAudioActive: Bool) -> [Peer] {
        let local = macAudioActive ? peers.first { $0.isLocal } : nil
        return (local.map { [$0] } ?? []) + peers.filter { $0.connected && !$0.isLocal }
    }
}
