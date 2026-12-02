import BMAP
import BoseKit
import BoseTransport
import Foundation

/// Everything a pair of headphones answers to a read, as JSON. Same format
/// as `bose-probe dump`, so a report from the app can be used like a probe.
public struct DeviceScanReport: Codable, Sendable {
    public struct Response: Codable, Sendable {
        public var op: String
        public var payload: String
    }

    public var identity: ProductIdentity?
    public var name: String
    public var firmware: String
    public var channel: UInt8
    public var capabilitySource: String
    public var capabilities: [String]
    public var discoveryRaw: [String: String]
    public var responses: [String: Response]
    public var unsolicited: [String: [String]]
    /// Set when the scan stopped early, e.g. the link dropped.
    public var stoppedEarly: String?

    public init(identity: ProductIdentity?, name: String, firmware: String, channel: UInt8,
                capabilitySource: String, capabilities: [String], discoveryRaw: [String: String],
                responses: [String: Response], unsolicited: [String: [String]], stoppedEarly: String? = nil) {
        self.identity = identity
        self.name = name
        self.firmware = firmware
        self.channel = channel
        self.capabilitySource = capabilitySource
        self.capabilities = capabilities
        self.discoveryRaw = discoveryRaw
        self.responses = responses
        self.unsolicited = unsolicited
        self.stoppedEarly = stoppedEarly
    }

    public func json() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(self)
    }
}

/// Read-only scan: sends only `get`, to every function of every block except
/// firmware update (block 3). Takes the channel over; closes it when done.
public enum DeviceScan {
    public static let blocks = Array(UInt8(0)...31).filter { $0 != FunctionBlockListing.excludedBlock }

    /// `progress(done, total)` is called after each block.
    public static func run(channel: any ByteChannel, identity: ProductIdentity?, channelID: UInt8 = 0,
                           fallbackName: String, deadline: Duration = .seconds(1),
                           progress: @Sendable (Int, Int) async -> Void = { _, _ in }) async -> DeviceScanReport {
        let correlator = RequestCorrelator(channel: channel)
        await correlator.start()
        let listener = Task {
            var seen: [String: [String]] = [:]
            for await packet in correlator.notifications {
                seen[packet.address.description, default: []].append("\(packet.op) \(hex(packet.payload))")
            }
            return seen
        }

        let profile = ProductProfiles.profile(for: identity)
        let capabilities = await CapabilityResolver.resolve(correlator: correlator, profile: profile,
                                                            knownProduct: profile.identity != nil, sweepAddresses: [])
        var discoveryRaw: [String: String] = [:]
        var responses: [String: DeviceScanReport.Response] = [:]
        var payloads: [FunctionAddress: [UInt8]] = [:]
        var stoppedEarly: String?

        scan: for (done, block) in blocks.enumerated() {
            for function in UInt8(0)...31 {
                let address = FunctionAddress(block, function)
                let request = BMAPRequest(packet: BMAPPacket(address: address, op: .get, payload: []), deadline: deadline)
                let reply: BMAPPacket
                do {
                    guard let answer = try await correlator.send(request).reply else { continue }
                    reply = answer
                } catch .device(let code, _) {
                    reply = BMAPPacket(address: address, op: .error, payload: [code.rawValue])
                } catch .timeout {
                    continue
                } catch {
                    stoppedEarly = "\(address): \(error)"
                    break scan
                }
                responses[address.description] = .init(op: "\(reply.op)", payload: hex(reply.payload))
                if reply.op != .error { payloads[address] = reply.payload }
                if function == 1 { discoveryRaw[address.description] = "\(reply.op) \(hex(reply.payload))" }
            }
            await progress(done + 1, blocks.count)
        }

        await correlator.shutdown()
        let unsolicited = await listener.value
        let name = payloads[FunctionAddress(1, 2)].map { ByteReader.cString($0.dropFirst()) } ?? fallbackName
        let firmware = payloads[FunctionAddress(0, 5)].map { String(decoding: $0, as: UTF8.self) } ?? ""
        return DeviceScanReport(
            identity: identity, name: name.isEmpty ? fallbackName : name,
            firmware: firmware.trimmingCharacters(in: .controlCharacters.union(.whitespacesAndNewlines)),
            channel: channelID, capabilitySource: capabilities.source.rawValue,
            capabilities: capabilities.addresses.map(\.description).sorted(),
            discoveryRaw: discoveryRaw, responses: responses, unsolicited: unsolicited, stoppedEarly: stoppedEarly
        )
    }
}
