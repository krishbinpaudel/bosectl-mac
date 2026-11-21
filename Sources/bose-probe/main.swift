// bose-probe — read-only exploration of a connected Bose headphone.
//
//   bose-probe list                       paired Bose headphones and their identity
//   bose-probe dump [--out <path>]        get every function (except fblock 3), write JSON
//   bose-probe get <fblock.function> [hex] one raw get
//   bose-probe session [--trace]          connect like the app does and print what it would show
//   bose-probe watch [seconds]            print every packet the headphones send unprompted
//   bose-probe diff [dump.json]           read everything, wait for you to change a setting, show what changed
//   bose-probe send <op> <f.n> <hex|-> [s]  send one packet (start/setget/set — changes state!) and print replies for s seconds
//
// `list`, `dump` and `get` only send `get`. `session` sends exactly what the
// app sends on connect: reads, plus the mode-list request (31.1 START).

import BMAP
import BoseKit
import BoseSystem
import BoseTransport
import Foundation

struct ProbeFailure: Error, CustomStringConvertible {
    let description: String
}

struct DumpReport: Codable {
    struct Response: Codable {
        var op: String
        var payload: String
    }

    var identity: ProductIdentity?
    var name: String
    var firmware: String
    var channel: UInt8
    var capabilitySource: String
    var capabilities: [String]
    var discoveryRaw: [String: String]
    var responses: [String: Response]
    var unsolicited: [String: [String]]
}

func hex(_ bytes: [UInt8]) -> String {
    bytes.map { String(format: "%02x", $0) }.joined(separator: " ")
}

func parseHex(_ text: String) throws -> [UInt8] {
    let digits = text.filter(\.isHexDigit)
    guard digits.count.isMultiple(of: 2) else { throw ProbeFailure(description: "odd number of hex digits") }
    var bytes: [UInt8] = []
    var index = digits.startIndex
    while index < digits.endIndex {
        let next = digits.index(index, offsetBy: 2)
        bytes.append(UInt8(digits[index..<next], radix: 16)!)
        index = next
    }
    return bytes
}

func parseAddress(_ text: String) throws -> FunctionAddress {
    let parts = text.split(separator: ".")
    guard parts.count == 2, let block = UInt8(parts[0]), let function = UInt8(parts[1]) else {
        throw ProbeFailure(description: "expected <fblock.function>, e.g. 2.2")
    }
    guard block != FunctionBlockListing.excludedBlock else {
        throw ProbeFailure(description: "fblock 3 (firmware update) is never probed")
    }
    return FunctionAddress(block, function)
}

func connectedHeadphones() async throws -> PairedHeadphones {
    let all = await PairedHeadphonesLocator.find()
    let audio = AudioRouteObserver()
    guard let target = PairedHeadphonesLocator.attachable(all, hasAudioRoute: { audio.isOutputAvailable(for: $0) }) else {
        throw ProbeFailure(description: all.isEmpty
            ? "No paired Bose headphones found."
            : "Bose headphones are paired but not connected to this Mac.")
    }
    return target
}

func open(_ headphones: PairedHeadphones) async throws -> (RFCOMMByteChannel, RequestCorrelator) {
    let profile = ProductProfiles.profile(for: headphones.identity)
    let channel = try await RFCOMMByteChannel.open(address: headphones.address,
                                                   preferredChannels: profile.preferredChannels)
    let correlator = RequestCorrelator(channel: channel)
    await correlator.start()
    return (channel, correlator)
}

func get(_ correlator: RequestCorrelator, _ address: FunctionAddress, _ payload: [UInt8] = [],
         deadline: Duration = .seconds(1)) async -> BMAPPacket? {
    let request = BMAPRequest(packet: BMAPPacket(address: address, op: .get, payload: payload), deadline: deadline)
    switch await Result(catching: { () async throws(TransportError) in try await correlator.send(request) }) {
    case .success(let response): return response.reply
    case .failure(.device(let code, _)):
        return BMAPPacket(address: address, op: .error, payload: [code.rawValue])
    case .failure: return nil
    }
}

func list() async {
    let all = await PairedHeadphonesLocator.find()
    let audio = AudioRouteObserver()
    if all.isEmpty { print("No paired Bose headphones found.") }
    for headphones in all {
        // IOBluetooth's flag is only trustworthy when true; a CoreAudio output also proves a connection.
        let state = headphones.connected ? "connected  " : audio.isOutputAvailable(for: headphones.address) ? "audio route" : "no link    "
        print("\(headphones.address)  \(state)  "
              + "\(headphones.identity.map(String.init(describing:)) ?? "no Device ID record")  \(headphones.name)")
    }
}

func dump(to path: String?) async throws {
    let headphones = try await connectedHeadphones()
    let (channel, correlator) = try await open(headphones)
    print("Connected to \(headphones.name) on RFCOMM channel \(channel.channelID). Probing…")

    var unsolicited: [String: [String]] = [:]
    let listener = Task {
        var seen: [String: [String]] = [:]
        for await packet in correlator.notifications {
            seen[packet.address.description, default: []].append("\(packet.op) \(hex(packet.payload))")
        }
        return seen
    }

    let profile = ProductProfiles.profile(for: headphones.identity)
    let capabilities = await CapabilityResolver.resolve(correlator: correlator, profile: profile,
                                                        knownProduct: profile.identity != nil, sweepAddresses: [])
    var discoveryRaw: [String: String] = [:]
    if let listing = await get(correlator, FunctionBlockListing.blocksAddress) {
        discoveryRaw[listing.address.description] = "\(listing.op) \(hex(listing.payload))"
    }

    var responses: [String: DumpReport.Response] = [:]
    for block in UInt8(0)...31 where block != FunctionBlockListing.excludedBlock {
        for function in UInt8(0)...31 {
            let address = FunctionAddress(block, function)
            guard let reply = await get(correlator, address) else { continue }
            responses[address.description] = .init(op: "\(reply.op)", payload: hex(reply.payload))
            if function == 1 {   // Kept in the dump: evidence for how blocks answer.
                discoveryRaw[address.description] = "\(reply.op) \(hex(reply.payload))"
            }
        }
        print("  fblock \(block) done")
    }

    let name = responses["1.2"].map { ByteReader.cString(((try? parseHex($0.payload)) ?? [])[...]) } ?? headphones.name
    let firmware = responses["0.5"].flatMap { try? parseHex($0.payload) }.map { String(decoding: $0, as: UTF8.self) } ?? ""

    await correlator.shutdown()
    unsolicited = await listener.value

    let report = DumpReport(
        identity: headphones.identity, name: name,
        firmware: firmware.trimmingCharacters(in: .controlCharacters.union(.whitespacesAndNewlines)),
        channel: channel.channelID, capabilitySource: capabilities.source.rawValue,
        capabilities: capabilities.addresses.map(\.description).sorted(),
        discoveryRaw: discoveryRaw, responses: responses, unsolicited: unsolicited
    )
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    let data = try encoder.encode(report)
    if let path {
        try data.write(to: URL(fileURLWithPath: path))
        print("Wrote \(path): \(responses.count) responding functions.")
    } else {
        print(String(decoding: data, as: UTF8.self))
    }
}

func single(_ addressText: String, payloadText: String?) async throws {
    let address = try parseAddress(addressText)
    let payload = try payloadText.map(parseHex) ?? []
    let (_, correlator) = try await open(try await connectedHeadphones())
    defer { Task { await correlator.shutdown() } }
    guard let reply = await get(correlator, address, payload, deadline: .seconds(3)) else {
        throw ProbeFailure(description: "no reply from \(address)")
    }
    print("\(reply.address) \(reply.op) \(hex(reply.payload))")
}

/// Wraps a channel and prints every packet in both directions (`--trace`).
final class TracingChannel: ByteChannel {
    let events: AsyncStream<ChannelEvent>
    private let base: any ByteChannel

    init(_ base: any ByteChannel) {
        self.base = base
        let (stream, sink) = AsyncStream<ChannelEvent>.makeStream()
        events = stream
        let upstream = base.events
        Task {
            var framer = BMAPFramer()
            for await event in upstream {
                if case .bytes(let bytes) = event {
                    for packet in framer.push(bytes) {
                        print("  ← \(packet.address) \(packet.op) \(hex(packet.payload))")
                    }
                }
                sink.yield(event)
            }
            sink.finish()
        }
    }

    func write(_ bytes: [UInt8]) async throws(TransportError) {
        var framer = BMAPFramer()
        for packet in framer.push(bytes) { print("  → \(packet.address) \(packet.op) \(hex(packet.payload))") }
        try await base.write(bytes)
    }

    func close() async { await base.close() }
}

func session(trace: Bool) async throws {
    let headphones = try await connectedHeadphones()
    let profile = ProductProfiles.profile(for: headphones.identity)
    let channel = try await RFCOMMByteChannel.open(address: headphones.address,
                                                   preferredChannels: profile.preferredChannels)
    print("Connected to \(headphones.name) on channel \(channel.channelID); profile: \(profile.displayName)")
    let session = DeviceSession(channel: trace ? TracingChannel(channel) : channel, identity: headphones.identity)
    let started = ContinuousClock.now
    Task { await session.run() }
    var last: DeviceSnapshot?
    for await snapshot in session.snapshots {
        last = snapshot
        if snapshot.phase == .ready { break }
        if case .closed = snapshot.phase { break }
    }
    let elapsed = ContinuousClock.now - started
    await session.close()
    guard let snapshot = last else { throw ProbeFailure(description: "no snapshot") }
    print("phase: \(snapshot.phase) after \(elapsed.formatted(.units(allowed: [.seconds, .milliseconds])))")
    if let caps = snapshot.capabilities { print("capabilities: \(caps.source.rawValue), \(caps.addresses.count) functions") }
    print("features: \(snapshot.activeFeatures.map(\.rawValue).sorted().joined(separator: ", "))")
    if let info = snapshot[ProductInfo.self] { print("name: \(info.name)  firmware: \(info.firmware)") }
    if let battery = snapshot[Battery.self] { print("battery: \(battery.percent)%\(battery.charging ? " charging" : "")") }
    if let modes = snapshot[NoiseModes.self] {
        print("modes: \(modes.modes.map { "\($0.index)=\($0.name)(cnc \($0.cncLevel))" }.joined(separator: ", ")); current: \(modes.current.map(String.init) ?? "none")")
    }
    if let eq = snapshot[Equalizer.self] { print("eq: \(eq.bands.map { "\($0.name) \($0.value) [\($0.range)]" }.joined(separator: ", "))") }
    if let sidetone = snapshot[Sidetone.self] { print("sidetone: \(sidetone.level)") }
    if let multipoint = snapshot[Multipoint.self] { print("multipoint: \(multipoint.enabled)") }
    if let source = snapshot[AudioSource.self] { print("source: \(source.kind) \(source.activeAddress.map(String.init(describing:)) ?? "")") }
    for peer in snapshot[PairedDevices.self]?.peers ?? [] {
        print("peer: \(peer.address)  \(peer.displayName)  connected=\(peer.connected) local=\(peer.isLocal) bose=\(peer.isBoseProduct)")
    }
}

func watch(seconds: Int) async throws {
    let (_, correlator) = try await open(try await connectedHeadphones())
    print("Listening for \(seconds) s. Change mode, volume or connections on the headphones now…")
    let printer = Task {
        for await packet in correlator.notifications {
            print("  ← \(packet.address) \(packet.op) \(hex(packet.payload))")
        }
    }
    try? await Task.sleep(for: .seconds(seconds))   // listening window, not a device-state wait
    await correlator.shutdown()
    printer.cancel()
}

func sendCommand(_ opText: String, _ addressText: String, payloadText: String?, seconds: Int) async throws {
    let ops: [String: BMAPOperator] = ["start": .start, "setget": .setGet, "set": .set, "get": .get]
    guard let op = ops[opText.lowercased()] else { throw ProbeFailure(description: "op must be start, setget, set or get") }
    let address = try parseAddress(addressText)
    let payload = try payloadText.map(parseHex) ?? []
    let (_, correlator) = try await open(try await connectedHeadphones())
    let started = ContinuousClock.now
    let printer = Task {
        for await packet in correlator.notifications {
            let at = (ContinuousClock.now - started).formatted(.units(allowed: [.seconds, .milliseconds]))
            print("  \(at)  ← \(packet.address) \(packet.op) \(hex(packet.payload))")
        }
    }
    print("  → \(address) \(op) \(hex(payload))")
    // Sent without awaiting a reply so every answer shows up in the trace.
    _ = try await correlator.send(BMAPRequest(packet: BMAPPacket(address: address, op: op, payload: payload),
                                              completion: .noReply))
    try? await Task.sleep(for: .seconds(seconds))   // listening window, not a device-state wait
    await correlator.shutdown()
    printer.cancel()
}

func diff(dumpPath: String?) async throws {
    let path = try dumpPath ?? latestDump()
    let report = try JSONDecoder().decode(DumpReport.self, from: Data(contentsOf: URL(fileURLWithPath: path)))
    let addresses = report.responses.filter { $0.value.op == "status" }.keys
        .compactMap { try? parseAddress($0) }
        .sorted { ($0.fblock, $0.function) < ($1.fblock, $1.function) }
    let (_, correlator) = try await open(try await connectedHeadphones())

    func readAll() async -> [FunctionAddress: String] {
        var values: [FunctionAddress: String] = [:]
        for address in addresses {
            if let reply = await get(correlator, address) { values[address] = "\(reply.op) \(hex(reply.payload))" }
        }
        return values
    }

    print("Reading \(addresses.count) functions…")
    let before = await readAll()
    print("Now change ONE setting on the headphones (or in the Bose app), then press Return.")
    _ = readLine()
    let after = await readAll()
    await correlator.shutdown()

    var changed = 0
    for address in addresses where before[address] != after[address] {
        changed += 1
        print("  \(address)")
        print("    before: \(before[address] ?? "-")")
        print("    after:  \(after[address] ?? "-")")
    }
    print(changed == 0 ? "Nothing changed." : "\(changed) function(s) changed.")
}

func latestDump() throws -> String {
    let folder = URL(fileURLWithPath: "docs/devices")
    let dumps = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey]))?
        .filter { $0.pathExtension == "json" } ?? []
    guard let latest = dumps.max(by: {
        let a = (try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
        let b = (try? $1.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
        return a < b
    }) else { throw ProbeFailure(description: "no dump in docs/devices; run `make probe` first") }
    return latest.path
}

let arguments = Array(CommandLine.arguments.dropFirst())
do {
    switch arguments.first {
    case "list":
        await list()
    case "dump":
        let out = arguments.firstIndex(of: "--out").flatMap { arguments.indices.contains($0 + 1) ? arguments[$0 + 1] : nil }
        try await dump(to: out)
    case "diff":
        try await diff(dumpPath: arguments.dropFirst().first)
    case "watch":
        try await watch(seconds: arguments.dropFirst().first.flatMap(Int.init) ?? 30)
    case "send" where arguments.count >= 3:
        // send <op> <f.n> <hex|-> [seconds]
        let rest = Array(arguments.dropFirst(3))
        let payload = rest.first.flatMap { $0 == "-" ? nil : $0 }
        let seconds = rest.dropFirst().first.flatMap(Int.init) ?? 10
        try await sendCommand(arguments[1], arguments[2], payloadText: payload, seconds: seconds)
    case "session":
        try await session(trace: arguments.contains("--trace"))
    case "get" where arguments.count >= 2:
        try await single(arguments[1], payloadText: arguments.count > 2 ? arguments[2] : nil)
    default:
        print("usage: bose-probe list | dump [--out <path>] | get <fblock.function> [hex] | session [--trace] | watch [seconds] | diff [dump.json]")
        exit(64)
    }
} catch {
    FileHandle.standardError.write(Data("bose-probe: \(error)\n".utf8))
    exit(1)
}
