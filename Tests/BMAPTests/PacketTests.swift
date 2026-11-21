import Testing
@testable import BMAP

@Suite struct PacketTests {
    @Test func encodesHeaderAndPayload() throws {
        let packet = BMAPPacket(address: .init(31, 3), op: .start, payload: [2, 0])
        #expect(try packet.encoded() == [31, 3, 0x05, 2, 2, 0])
    }

    @Test func encodesDeviceIDAndPort() throws {
        let packet = BMAPPacket(address: .init(1, 7), deviceID: 1, port: 2, op: .setGet, payload: [])
        #expect(try packet.encoded() == [1, 7, 0x62, 0])
    }

    @Test func rejectsOversizedPayload() {
        let packet = BMAPPacket(address: .init(0, 0), op: .set, payload: .init(repeating: 0, count: 256))
        #expect(throws: BMAPEncodeError.payloadTooLong(256)) { try packet.encoded() }
    }

    @Test func terminalOperators() {
        #expect(BMAPOperator.status.isTerminal)
        #expect(BMAPOperator.result.isTerminal)
        #expect(BMAPOperator.error.isTerminal)
        #expect(!BMAPOperator.processing.isTerminal)
        #expect(!BMAPOperator.get.isTerminal)
    }

    @Test func addressDescription() {
        #expect(FunctionAddress(31, 3).description == "31.3")
    }

    @Test func errorCodeMapping() {
        #expect(DeviceErrorCode(rawValue: 12) == .deviceBusy)
        #expect(DeviceErrorCode(rawValue: 4) == .unsupportedFunction)
        #expect(DeviceErrorCode(rawValue: 20) == .insecureTransport)
        #expect(DeviceErrorCode(rawValue: 99) == .other(99))
    }

    @Test func errorCodeRawValueRoundTrips() {
        for raw in UInt8.min...UInt8.max {
            #expect(DeviceErrorCode(rawValue: raw).rawValue == raw)
        }
    }
}
