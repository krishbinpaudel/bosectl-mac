import Testing
@testable import BMAP

@Suite struct ByteReaderTests {
    @Test func readerThrowsPastEnd() throws {
        var reader = ByteReader([1, 2], context: .init(4, 5))
        _ = try reader.u8()
        _ = try reader.u8()
        #expect(throws: DecodeError.self) { try reader.u8() }
    }

    @Test func readerErrorCarriesContextAndOffset() {
        var reader = ByteReader([1], context: .init(4, 5))
        do {
            _ = try reader.bytes(3)
            Issue.record("expected throw")
        } catch {
            #expect(error.address == FunctionAddress(4, 5))
            #expect(error.offset == 0)
        }
    }

    @Test func readerSignedByte() throws {
        var reader = ByteReader([0xF6], context: .init(1, 7))
        #expect(try reader.i8() == -10)
    }

    @Test func readerAddressAndSkip() throws {
        var reader = ByteReader([9, 0x04, 0x2E, 0xC1, 0x4E, 0x77, 0x3D], context: .init(4, 4))
        try reader.skip(1)
        #expect(try reader.address().description == "04:2E:C1:4E:77:3D")
        #expect(reader.remaining == 0)
    }

    @Test func peekDoesNotAdvance() {
        let reader = ByteReader([7, 8], context: .init(0, 0))
        #expect(reader.peek(at: 1) == 8)
        #expect(reader.peek(at: 2) == nil)
        #expect(reader.remaining == 2)
    }

    @Test func cStringStopsAtNulAndTrims() {
        #expect(ByteReader.cString([0x01, 0x51, 0x43, 0x00, 0x41][...]) == "QC")
        #expect(ByteReader.cString([0x51, 0x43, 0x0A][...]) == "QC")
        #expect(ByteReader.cString([][...]) == "")
    }

    @Test func writerEncodes() {
        var writer = ByteWriter()
        writer.u8(1)
        writer.i8(-4)
        writer.address(BluetoothAddress(string: "04:2E:C1:4E:77:3D")!)
        #expect(writer.bytes == [1, 0xFC, 0x04, 0x2E, 0xC1, 0x4E, 0x77, 0x3D])
    }
}
