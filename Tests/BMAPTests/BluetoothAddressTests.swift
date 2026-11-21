import Testing
@testable import BMAP

@Suite struct BluetoothAddressTests {
    @Test func addressRoundTrip() {
        let address = BluetoothAddress(string: "bc-87-fa-5b-fb-d7")
        #expect(address?.description == "BC:87:FA:5B:FB:D7")
        #expect(address?.bytes == [0xBC, 0x87, 0xFA, 0x5B, 0xFB, 0xD7])
    }

    @Test func rejectsMalformed() {
        #expect(BluetoothAddress(string: "zz:00") == nil)
        #expect(BluetoothAddress(string: "BC:87:FA:5B:FB") == nil)
        #expect(BluetoothAddress(string: "BC:87:FA:5B:FB:D7:00") == nil)
        #expect(BluetoothAddress(string: "BC:87:FA:5B:FB:1D7") == nil)
        #expect(BluetoothAddress(bytes: [1, 2, 3]) == nil)
    }

    @Test func zeroAddress() {
        #expect(BluetoothAddress(bytes: [0, 0, 0, 0, 0, 0])?.isZero == true)
        #expect(BluetoothAddress(bytes: [0, 0, 0, 0, 0, 1])?.isZero == false)
    }
}
