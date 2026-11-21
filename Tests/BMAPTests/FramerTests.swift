import Testing
@testable import BMAP

@Suite struct FramerTests {
    @Test func framesAcrossEverySplitPoint() {
        let wire: [UInt8] = [2, 2, 0x03, 1, 80, 31, 6, 0x03, 2, 1, 0]
        for split in 0...wire.count {
            var framer = BMAPFramer()
            let out = framer.push(Array(wire[..<split])) + framer.push(Array(wire[split...]))
            #expect(out.map(\.address) == [.init(2, 2), .init(31, 6)], "split at \(split)")
            #expect(out.first?.payload == [80])
            #expect(out.first?.op == .status)
            #expect(framer.bufferedByteCount == 0)
        }
    }

    @Test func decodesFlags() {
        var framer = BMAPFramer()
        let out = framer.push([1, 7, 0x62, 0])
        #expect(out == [BMAPPacket(address: .init(1, 7), deviceID: 1, port: 2, op: .setGet)])
    }

    @Test func holdsPartialTail() {
        var framer = BMAPFramer()
        #expect(framer.push([2, 2, 0x03, 3, 1]).isEmpty)
        #expect(framer.bufferedByteCount == 5)
        #expect(framer.push([2, 3]).first?.payload == [1, 2, 3])
    }

    /// BMAP has no sync marker, so resync is only guaranteed when the bytes the
    /// framer slides over cannot form a valid header. Here one garbage byte
    /// puts the function byte 11 (0x0B, invalid operator) in the flags slot.
    @Test func resyncsOnInvalidOperator() {
        var framer = BMAPFramer()
        let out = framer.push([0xAA, 1, 11, 0x03, 1, 50])
        #expect(out == [BMAPPacket(address: .init(1, 11), op: .status, payload: [50])])
        #expect(framer.takeDroppedByteCount() == 1)
        #expect(framer.takeDroppedByteCount() == 0)
    }

    @Test func dropsWhenOverCapacity() {
        var framer = BMAPFramer()
        _ = framer.push([1, 1, 0x03, 255] + .init(repeating: 0, count: 10))
        _ = framer.push(.init(repeating: 0x0F, count: BMAPFramer.maxBuffered))
        #expect(framer.bufferedByteCount <= BMAPFramer.maxBuffered)
    }
}
