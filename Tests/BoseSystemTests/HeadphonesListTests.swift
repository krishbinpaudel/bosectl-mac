import BMAP
import BoseKit
import Foundation
import Testing
@testable import BoseSystem

private func headphones(_ address: String, _ name: String) -> PairedHeadphones {
    PairedHeadphones(address: BluetoothAddress(string: address)!, name: name, connected: false, identity: nil)
}

private func scratchFile() -> URL {
    FileManager.default.temporaryDirectory
        .appendingPathComponent("BosectlTests-\(UUID().uuidString)")
        .appendingPathComponent("headphones.json")
}

private func decoded(_ url: URL) throws -> [String: Any] {
    try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as! [String: Any]
}

@Suite struct HeadphonesListTests {
    @Test func writesAddressesAndNames() throws {
        let url = scratchFile()
        HeadphonesList.publish([headphones("68:F2:1F:D7:03:D0", "Bosekrish"),
                                headphones("bc-87-fa-5b-fb-d7", "Office")], to: url)

        let json = try decoded(url)
        #expect(json["version"] as? Int == 1)
        let entries = json["headphones"] as? [[String: String]]
        #expect(entries == [["address": "68:F2:1F:D7:03:D0", "name": "Bosekrish"],
                            ["address": "BC:87:FA:5B:FB:D7", "name": "Office"]])
    }

    @Test func anEmptyScanKeepsTheLastList() throws {
        // Bluetooth off or permission missing reads as "nothing paired"; that
        // mustn't tell the Hammerspoon script there are no headphones.
        let url = scratchFile()
        HeadphonesList.publish([headphones("68:F2:1F:D7:03:D0", "Bosekrish")], to: url)
        HeadphonesList.publish([], to: url)

        let entries = try decoded(url)["headphones"] as? [[String: String]]
        #expect(entries?.count == 1)
    }

    @Test func anUnchangedListDoesNotRewriteTheFile() throws {
        let url = scratchFile()
        let list = [headphones("68:F2:1F:D7:03:D0", "Bosekrish")]
        HeadphonesList.publish(list, to: url)
        let first = try FileManager.default.attributesOfItem(atPath: url.path)[.modificationDate] as? Date
        Thread.sleep(forTimeInterval: 0.05)
        HeadphonesList.publish(list, to: url)
        let second = try FileManager.default.attributesOfItem(atPath: url.path)[.modificationDate] as? Date
        #expect(first == second)
    }

    @Test func livesInApplicationSupport() {
        #expect(HeadphonesList.defaultURL.path.hasSuffix("Library/Application Support/bosectl/headphones.json"))
    }
}
