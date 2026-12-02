import BMAP
import BoseKit
import BoseTransport
import Foundation
import Synchronization
import Testing
@testable import BoseSystem

private func scratchLog() -> (FileLogSink, URL) {
    let url = FileManager.default.temporaryDirectory
        .appendingPathComponent("DiagnosticsTests-\(UUID().uuidString)/protocol.log")
    return (FileLogSink(url: url), url)
}

@Suite struct TracingByteChannelTests {
    @Test func recordsPacketsBothWaysAndTheClose() async throws {
        let (sink, url) = scratchLog()
        let device = ScriptedDevice(handlers: [FunctionAddress(0, 5): { _ in
            [BMAPPacket(address: FunctionAddress(0, 5), op: .status, payload: Array("1.2.3".utf8))]
        }])
        let channel = TracingByteChannel(device, label: "QC35 II", sink: sink)
        let correlator = RequestCorrelator(channel: channel)
        await correlator.start()
        _ = try await correlator.send(BMAPRequest(packet: BMAPPacket(address: FunctionAddress(0, 5), op: .get, payload: [])))
        await device.closeRemotely("gone")
        try await Task.sleep(for: .milliseconds(50))
        let text = try String(contentsOf: url, encoding: .utf8)
        #expect(text.contains("QC35 II → 0.5 get"))
        #expect(text.contains("QC35 II ← 0.5 status 31 2e 32 2e 33"))
        #expect(text.contains("QC35 II closed: gone"))
    }
}

@Suite struct DeviceScanTests {
    func device() -> ScriptedDevice {
        ScriptedDevice(handlers: [
            FunctionAddress(1, 2): { _ in [BMAPPacket(address: FunctionAddress(1, 2), op: .status, payload: [0] + Array("Bose QC35 II".utf8))] },
            FunctionAddress(0, 5): { _ in [BMAPPacket(address: FunctionAddress(0, 5), op: .status, payload: Array("4.5.2".utf8))] },
        ])
    }

    @Test func readsEveryFunctionExceptFirmwareUpdate() async {
        let device = device()
        let progress = Mutex<[Int]>([])
        let report = await DeviceScan.run(channel: device, identity: nil, fallbackName: "Headphones") { done, _ in
            progress.withLock { $0.append(done) }
        }
        #expect(report.name == "Bose QC35 II")
        #expect(report.firmware == "4.5.2")
        #expect(report.responses["0.5"]?.op == "status")
        #expect(report.responses["2.7"]?.op == "error")
        let writes = await device.writes
        #expect(!writes.contains { $0.address.fblock == FunctionBlockListing.excludedBlock })
        #expect(writes.allSatisfy { $0.op == .get })
        #expect(progress.withLock { $0.last } == DeviceScan.blocks.count)
    }

    @Test func encodesLikeBoseProbe() throws {
        let report = DeviceScanReport(identity: nil, name: "x", firmware: "1", channel: 8, capabilitySource: "seed",
                                      capabilities: ["1.2"], discoveryRaw: [:],
                                      responses: ["1.2": .init(op: "status", payload: "00")], unsolicited: [:])
        let json = String(decoding: try report.json(), as: UTF8.self)
        #expect(json.contains("\"capabilitySource\" : \"seed\""))
        #expect(json.contains("\"responses\""))
    }
}
