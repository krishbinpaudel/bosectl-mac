import BoseKit
import IOBluetooth

/// Reads the Bluetooth Device ID (PnP Information) SDP record, which carries
/// the vendor and product IDs. This is how BoseBuddy recognises Bose products
/// and picks a product profile, rather than guessing from device names.
enum DeviceIDRecord {
    static let serviceClass: UInt16 = 0x1200
    static let vendorIDAttribute: BluetoothSDPServiceAttributeID = 0x0201
    static let productIDAttribute: BluetoothSDPServiceAttributeID = 0x0202

    /// nil if the record isn't in the device's cached SDP results.
    static func identity(of device: IOBluetoothDevice) -> ProductIdentity? {
        guard let uuid = IOBluetoothSDPUUID(uuid16: serviceClass),
              let record = device.getServiceRecord(for: uuid),
              let vendor = number(record, vendorIDAttribute),
              let product = number(record, productIDAttribute) else { return nil }
        return ProductIdentity(vendorID: vendor, productID: product)
    }

    private static func number(_ record: IOBluetoothSDPServiceRecord,
                               _ attribute: BluetoothSDPServiceAttributeID) -> UInt16? {
        guard let element = record.getAttributeDataElement(attribute),
              let value = element.getNumberValue() else { return nil }
        return UInt16(truncatingIfNeeded: value.intValue)
    }
}
