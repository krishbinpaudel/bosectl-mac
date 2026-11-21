// bose-probe — read-only exploration of a connected Bose headphone.
//
//   bose-probe list                       paired Bose headphones and their identity
//   bose-probe dump [--out <path>]        get every function (except fblock 3), write JSON
//   bose-probe get <fblock.function> [hex] one raw get
//
// It only ever sends `get`, which reads state and never changes it.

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
            if function == FunctionBlockListing.functionsInBlock {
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

let arguments = Array(CommandLine.arguments.dropFirst())
do {
    switch arguments.first {
    case "list":
        await list()
    case "dump":
        let out = arguments.firstIndex(of: "--out").flatMap { arguments.indices.contains($0 + 1) ? arguments[$0 + 1] : nil }
        try await dump(to: out)
    case "get" where arguments.count >= 2:
        try await single(arguments[1], payloadText: arguments.count > 2 ? arguments[2] : nil)
    default:
        print("usage: bose-probe list | dump [--out <path>] | get <fblock.function> [hex]")
        exit(64)
    }
} catch {
    FileHandle.standardError.write(Data("bose-probe: \(error)\n".utf8))
    exit(1)
}
