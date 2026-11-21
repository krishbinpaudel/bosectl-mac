# BoseBuddy Layered Rebuild Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Replace BoseBuddy's monolithic, polling-based implementation with a layered Swift package (protocol → transport → device features → app) that reaches feature parity with v1.1.4, adds the `bose-probe` tool, and applies a baseline Liquid Glass look.

**Architecture:** Four library layers with one-way dependencies: `BMAP` (pure codec), `BoseTransport` (event-driven RFCOMM and request/response correlation), `BoseKit` (device session, capability resolution, one module per feature, product profiles as data) and `BoseSystem` (IOBluetooth discovery, CoreAudio, preferences, logging). On top sit the `BoseBuddy` app and the `bose-probe` CLI. Everything above the transport runs against a scripted fake device in tests.

**Tech Stack:** Swift 6.4 (language mode 6, strict concurrency), SwiftPM, Swift Testing (`import Testing`), IOBluetooth, CoreAudio, SwiftUI with `glassEffect`, AppKit `NSStatusItem`/`NSPopover`, `os.Logger`, ServiceManagement. Xcode 27.2 / macOS SDK 27.2 on the dev machine.

**Spec:** `docs/superpowers/specs/2026-11-20-bmap-architecture-design.md`

## Global Constraints

- Deployment target **macOS 26.0** (`.macOS(.v26)`, `LSMinimumSystemVersion` 26.0). Universal binary arm64 + x86_64.
- Swift language mode 6 with complete strict concurrency for every target. No `@unchecked Sendable` except the one IOBluetooth-confined driver class, which must document its thread confinement.
- Dependencies: `BoseBuddy → BoseBuddyCore → BoseKit, BoseSystem`; `bose-probe → BoseKit, BoseSystem`; `BoseSystem → BoseKit`; `BoseKit → BoseTransport → BMAP`. No third-party packages.
- **No fixed `sleep` used to wait for device state.** `Task.sleep` is allowed only (a) as the timeout arm of a deadline race, (b) as read-back backoff inside `FeatureContext.readBack`, (c) inside `RefreshScheduler` intervals.
- **No run-loop polling loops** (`RunLoop.run(mode:before:)` in a loop is banned).
- **No branching on product-name substrings** in feature logic. Product identity comes from the Bluetooth Device ID SDP record (vendor `0x009E` = Bose, product ID such as `0x4075`).
- **A write is only ever sent to an address in the session's `CapabilitySet`.**
- The app never starts a Mac audio connection (CONNECT 4.1 to the local MAC) without an explicit user action. The control link attaches only when IOBluetooth reports the headphones connected or a matching CoreAudio output exists. There is no reconnect retry loop.
- Bundle ID `com.bosebuddy.app`. Keep signing with `--identifier com.bosebuddy.app --requirements '=designated => identifier "com.bosebuddy.app"'`.
- Preserve these UserDefaults keys and their defaults: `showBatteryInMenuBar` (true), `confirmBeforeSwitch` (false), `hasCompletedOnboarding` (false), `showUnnamedDevices` (false).
- Firmware update (fblock 3) and BLE are out of scope. Never send anything to fblock 3.
- Logs: `os.Logger(subsystem: "com.bosebuddy.app", category:)` plus a capped file at `~/Library/Logs/BoseBuddy.log`.
- Default request deadline **2.8 s**. Peer connect **4.0 s** reply, then confirmation up to **7 s**. Mode set **3.0 s**. Mode list collection **2.8 s** soft deadline. RFCOMM open **8 s** total, **2.5 s** per channel.

## Review Focus

1. **Link drops mid-request** (headphones walk out of range during an EQ drag): the pending request fails promptly with `TransportError.linkClosed`, not a timeout after 2.8 s. The session goes to `.closed` and the UI shows Disconnected without hanging. *Pinned in Task 3 (`linkClosedFailsAllPending`) and Task 10 (`linkLossClosesSession`).*
2. **Rapid repeated commands** (user drags an EQ slider and sends 10 sets in 300 ms): requests serialize, the final value wins, and nothing interleaves or is dropped. *Pinned in Task 3 (`requestsSerializeInOrder`) and Task 8 (`eqCoalescesRapidSets`).*
3. **Unsolicited packet arrives while a request to a different address is pending** (battery notification during a peer read): the notification is routed to subscribers and does not complete the wrong request. *Pinned in Task 3 (`unmatchedPacketBecomesNotification`).*
4. **A device that answers `error` to a feature the profile seeds** (firmware update removed sidetone): that feature is dropped from the snapshot after load fails with `unsupportedFunction`/`unsupportedBlock`, and the rest of the session still reaches `.ready`. *Pinned in Task 10 (`featureLoadErrorDropsOnlyThatFeature`).*
5. **Malformed or truncated payloads** (peer info shorter than 7 bytes, mode record shorter than 38): decoders throw `DecodeError`, the item is skipped, and the app doesn't crash or show a garbage name. *Pinned in Task 1 (`readerThrowsPastEnd`), Task 7 (`modeRecordTooShortIsSkipped`) and Task 9 (`shortPeerInfoYieldsUnnamedPeer`).*

---

## File Structure

```
Package.swift
Legacy/                         old sources, moved in Task 1, deleted in Task 14
Sources/
  BMAP/
    FunctionAddress.swift       FunctionAddress, BMAPOperator
    BMAPPacket.swift            packet value + encode
    BMAPFramer.swift            streaming decoder
    ByteReader.swift            ByteReader, ByteWriter, DecodeError
    BluetoothAddress.swift      6-byte address value type
    DeviceErrorCode.swift       typed device error codes
  BoseTransport/
    ByteChannel.swift           protocol ByteChannel + ChannelEvent
    RequestCorrelator.swift     actor: framing, matching, deadlines, notifications
    TransportError.swift
    Request.swift               BMAPRequest, CompletionRule, Response
    RFCOMMByteChannel.swift     IOBluetooth implementation of ByteChannel
  BoseKit/
    Core/
      ProductIdentity.swift
      CapabilitySet.swift
      ProductProfile.swift      profile struct + registry (data)
      Feature.swift             Feature protocol, FeatureID, RefreshPolicy
      FeatureContext.swift      typed request helpers, readBack, awaitNotification
      NotificationHub.swift
      CapabilityResolver.swift
      Deadline.swift            withDeadline helper
    Features/
      ProductInfo.swift
      Battery.swift
      AudioSource.swift
      NoiseModes.swift
      Equalizer.swift
      Sidetone.swift
      Multipoint.swift
      PairedDevices.swift
      PairingMode.swift
      Power.swift
      FeatureRegistry.swift     the one list of feature types
    Policy/
      PeerSwitchPolicy.swift
    Session/
      DeviceSession.swift       actor
      DeviceSnapshot.swift
      RefreshScheduler.swift
    Preview/
      ScriptedDevice.swift      ByteChannel fake that answers BMAP requests
      PreviewFixtures.swift     QC Headphones fixture script
  BoseSystem/
    PairedHeadphonesLocator.swift
    DeviceIDRecord.swift        SDP PnP record → ProductIdentity
    BluetoothConnectionObserver.swift
    AudioRouteObserver.swift
    Preferences.swift
    LoginItem.swift
    Log.swift                   Logger categories + FileLogSink
  BoseBuddy/                    executable: shell only
    main.swift
    AppDelegate.swift
    StatusItemController.swift
  BoseBuddyCore/                library: app logic + views (testable)
    AppModel.swift
    LiveHeadphoneEnvironment.swift
    ConnectionCoordinator.swift
    UserMessage.swift           error → user-facing text, in one place
    Views/
      PopoverView.swift
      HeaderView.swift
      DevicesSection.swift
      PeerRow.swift
      SwitchPrompt.swift
      ModesSection.swift
      SoundSection.swift
      SettingsMenu.swift
      Banners.swift
      OnboardingView.swift
      Glass.swift               shared glass modifiers
  bose-probe/
    main.swift
Tests/
  BMAPTests/
  BoseTransportTests/
  BoseKitTests/
  BoseSystemTests/
  BoseBuddyTests/
docs/devices/0x4075.json        committed by the owner after the probe checkpoint
docs/hardware-checklist.md
```

## Byte layouts (from v1.1.4, used by the feature tasks)

All payload offsets are into the BMAP payload. Addresses are `fblock.function`.

| Feature | Read | Decode | Write |
|---|---|---|---|
| Firmware | `0.5` get | UTF-8, trim control chars and whitespace | — |
| Product name | `1.2` get | string up to first NUL, trim leading/trailing bytes `< 0x20` | — |
| Battery | `2.2` get | `[0]` = percent | — |
| Charging | `2.3` get | `[0] != 0` | — |
| Source | `5.1` get | `[2]` = kind (0 none, 1 bluetooth, 2 aux). If bluetooth and count ≥ 9, `[3..<9]` = active MAC | — |
| Current mode | `31.3` get | `[0]`, `0xFF` = none | `31.3` start `[index, 0x00]` |
| Mode list | `31.1` start | collect `31.6` packets. Each needs ≥ 38 bytes: `[0]` index (skip `0xFF`), `[6..<38]` name, CNC at `[38]` if count ≥ 48 else `[42]`. Skip empty names for index > 1 | — |
| EQ | `1.7` get | repeating groups of 4: `min:i8, max:i8, current:i8, bandID:u8`. Skip the group if `max <= min` | `1.7` setGet `[value:i8, bandID]` |
| Multipoint | `1.10` get | `[0] & 0x02 != 0` | `1.10` setGet `[on ? 1 : 0]` |
| Sidetone | `1.11` get | `[1]` if count ≥ 2 else 0 | `1.11` setGet `[0x01, level]` |
| Peer list | `4.4` get | from offset 1, 6-byte MACs, skip all-zero | — |
| Peer info | `4.5` get `[mac×6]` | `[6]` flags: `0x01` connected, `0x02` local, `0x04` Bose product. Name from `[10]` if Bose else `[9]` | — |
| Connect peer | — | — | `4.1` start `[0x00] + mac` → reply (error op ⇒ device error) |
| Disconnect peer | — | — | `4.2` start `mac`, **no reply** |
| Pairing mode | — | — | `4.8` start `[0x01]` |
| Power off | — | — | `7.4` start `[0x00]`, **no reply** |

Header: `[fblock, function, flags, length, payload…]`, `flags = deviceID<<6 | port<<4 | op`. Operators: set 0, get 1, setGet 2, status 3, error 4, start 5, result 6, processing 7. Error op payload `[0]` = error code (table in Task 1).

---

### Task 1: Package scaffold and BMAP core types

**Files:**
- Move: `Sources/*` → `Legacy/` (keep the subfolders). Modify `build.sh`: `SOURCES=$(find Legacy -name '*.swift' | sort)` so `make build` keeps producing the old app until Task 14.
- Create: `Package.swift`, `Sources/BMAP/{FunctionAddress,BMAPPacket,ByteReader,BluetoothAddress,DeviceErrorCode}.swift`
- Test: `Tests/BMAPTests/{PacketTests,ByteReaderTests,BluetoothAddressTests}.swift`

**Interfaces:**
- Produces:
  - `struct FunctionAddress: Hashable, Sendable, Codable, CustomStringConvertible { let fblock: UInt8; let function: UInt8; init(_ fblock: UInt8, _ function: UInt8) }`. Description is `"31.3"`.
  - `enum BMAPOperator: UInt8, Sendable { case set, get, setGet, status, error, start, result, processing }` (raw values 0…7). `var isTerminal: Bool` is true for status, error and result.
  - `struct BMAPPacket: Equatable, Sendable { var address: FunctionAddress; var deviceID: UInt8 = 0; var port: UInt8 = 0; var op: BMAPOperator; var payload: [UInt8] }`. `func encoded() throws(BMAPEncodeError) -> [UInt8]` throws `.payloadTooLong(Int)` above 255 bytes.
  - `struct ByteReader { init(_ bytes: [UInt8], context: FunctionAddress); var remaining: Int; mutating func u8() throws(DecodeError) -> UInt8; mutating func i8() throws(DecodeError) -> Int8; mutating func bytes(_ n: Int) throws(DecodeError) -> [UInt8]; mutating func skip(_ n: Int) throws(DecodeError); mutating func address() throws(DecodeError) -> BluetoothAddress; func peek(at offset: Int) -> UInt8?; static func cString(_ bytes: ArraySlice<UInt8>) -> String }`. `cString` stops at the first NUL and trims bytes `< 0x20` from both ends.
  - `struct ByteWriter { var bytes: [UInt8]; mutating func u8(_:); mutating func i8(_:); mutating func address(_:) }`
  - `struct DecodeError: Error, Equatable { let address: FunctionAddress; let offset: Int; let reason: String }`
  - `struct BluetoothAddress: Hashable, Sendable, Codable, CustomStringConvertible { let bytes: (6 bytes stored as [UInt8] with precondition count == 6); init?(bytes: [UInt8]); init?(string: String); var isZero: Bool }`. Description is uppercase colon form `BC:87:FA:5B:FB:D7`. `init(string:)` accepts `:` or `-` separators in either case.
  - `enum DeviceErrorCode: Equatable, Sendable { case unknown, badLength, checksum, unsupportedBlock, unsupportedFunction, operatorNotSupported, invalidData, dataUnavailable, temporaryFailure, timeout, invalidState, deviceNotFound, deviceBusy, invalidTransition, insecureTransport, other(UInt8); init(rawValue: UInt8) }`. Codes are 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 15, 20.

- [ ] **Step 1: Move legacy sources and write Package.swift**

`Package.swift`: swift-tools-version 6.2, platforms `.macOS(.v26)`, products: executable `BoseBuddy`, executable `bose-probe`. Declare every target from File Structure now; empty targets get a placeholder file. Each target sets `swiftSettings: [.swiftLanguageMode(.v6)]`. `BoseTransport` and `BoseSystem` link `IOBluetooth`. `BoseSystem` also links `CoreAudio` and `ServiceManagement`. Test targets: `BMAPTests`, `BoseTransportTests`, `BoseKitTests`, `BoseSystemTests`, `BoseBuddyTests`. App logic and views live in a library target `BoseBuddyCore` (depends on `BoseKit`, `BoseSystem`); the `BoseBuddy` executable depends on `BoseBuddyCore` and holds only `main.swift`, `AppDelegate.swift`, `StatusItemController.swift`. `BoseBuddyTests` depends on `BoseBuddyCore`.

- [ ] **Step 2: Write failing tests**

```swift
@Test func encodesHeaderAndPayload() throws {
    let p = BMAPPacket(address: .init(31, 3), op: .start, payload: [2, 0])
    #expect(try p.encoded() == [31, 3, 0x05, 2, 2, 0])
}
@Test func encodesDeviceIDAndPort() throws {
    let p = BMAPPacket(address: .init(1, 7), deviceID: 1, port: 2, op: .setGet, payload: [])
    #expect(try p.encoded() == [1, 7, 0x62, 0])
}
@Test func rejectsOversizedPayload() {
    #expect(throws: BMAPEncodeError.payloadTooLong(256)) {
        try BMAPPacket(address: .init(0, 0), op: .set, payload: .init(repeating: 0, count: 256)).encoded()
    }
}
@Test func readerThrowsPastEnd() {
    var r = ByteReader([1, 2], context: .init(4, 5))
    _ = try? r.u8(); _ = try? r.u8()
    #expect(throws: DecodeError.self) { try r.u8() }
}
@Test func readerSignedByte() throws {
    var r = ByteReader([0xF6], context: .init(1, 7)); #expect(try r.i8() == -10)
}
@Test func cStringStopsAtNulAndTrims() {
    #expect(ByteReader.cString([0x01, 0x51, 0x43, 0x00, 0x41][...]) == "QC")
}
@Test func addressRoundTrip() {
    let a = BluetoothAddress(string: "bc-87-fa-5b-fb-d7")
    #expect(a?.description == "BC:87:FA:5B:FB:D7")
    #expect(BluetoothAddress(string: "zz:00") == nil)
    #expect(BluetoothAddress(bytes: [0,0,0,0,0,0])?.isZero == true)
}
@Test func errorCodeMapping() {
    #expect(DeviceErrorCode(rawValue: 12) == .deviceBusy)
    #expect(DeviceErrorCode(rawValue: 99) == .other(99))
}
```

- [ ] **Step 3: Run `swift test --filter BMAPTests`.** Expected: compile failure, because the types are undefined.
- [ ] **Step 4: Implement the types listed under Interfaces.**
- [ ] **Step 5: Run `swift test --filter BMAPTests`** (expected: all pass) and `make build` (expected: the legacy app still builds).
- [ ] **Step 6: Commit** with message `build: add SwiftPM package and BMAP core types; move legacy sources`.

---

### Task 2: Streaming BMAP framer

**Files:**
- Create: `Sources/BMAP/BMAPFramer.swift`
- Test: `Tests/BMAPTests/FramerTests.swift`

**Interfaces:**
- Consumes: `BMAPPacket`, `BMAPOperator`, `FunctionAddress` (Task 1).
- Produces: `struct BMAPFramer { init(); mutating func push(_ chunk: [UInt8]) -> [BMAPPacket]; var bufferedByteCount: Int; static let maxBuffered = 64 * 1024 }`

Recovery policy: the length byte can never exceed 255, so any 4-byte header frames deterministically. An unknown operator nibble (8…15) is not a valid header: drop one byte and resync. If the buffer exceeds `maxBuffered`, drop everything (logged by the caller via a returned counter `droppedBytes: Int` property, reset on read).

- [ ] **Step 1: Write failing tests**

```swift
@Test func framesAcrossEverySplitPoint() {
    let wire: [UInt8] = [2, 2, 0x03, 1, 80,   31, 6, 0x03, 2, 1, 0]
    for split in 0...wire.count {
        var f = BMAPFramer()
        let out = f.push(Array(wire[..<split])) + f.push(Array(wire[split...]))
        #expect(out.map(\.address) == [.init(2, 2), .init(31, 6)])
        #expect(out[0].payload == [80])
        #expect(f.bufferedByteCount == 0)
    }
}
@Test func holdsPartialTail() {
    var f = BMAPFramer()
    #expect(f.push([2, 2, 0x03, 3, 1]).isEmpty)
    #expect(f.bufferedByteCount == 5)
}
@Test func resyncsOnInvalidOperator() {
    var f = BMAPFramer()
    let out = f.push([9, 9, 0x0C, 0, 2, 2, 0x03, 1, 50])  // op nibble 0xC is invalid → resync
    #expect(out.last?.address == .init(2, 2))
    #expect(out.last?.payload == [50])
}
@Test func dropsWhenOverCapacity() {
    var f = BMAPFramer()
    _ = f.push([1, 1, 0x03, 255] + .init(repeating: 0, count: 10))
    _ = f.push(.init(repeating: 0x0F, count: BMAPFramer.maxBuffered))
    #expect(f.bufferedByteCount <= BMAPFramer.maxBuffered)
}
```

- [ ] **Step 2: Run `swift test --filter FramerTests`.** Expected: FAIL.
- [ ] **Step 3: Implement `BMAPFramer`.**
- [ ] **Step 4: Run `swift test --filter BMAPTests`.** Expected: all pass.
- [ ] **Step 5: Commit** with message `feat(bmap): streaming framer with resync and capacity cap`.

---

### Task 3: Transport correlator

**Files:**
- Create: `Sources/BoseTransport/{ByteChannel,Request,TransportError,RequestCorrelator}.swift`
- Test: `Tests/BoseTransportTests/{CorrelatorTests,FakeByteChannel}.swift`

**Interfaces:**
- Consumes: `BMAPFramer`, `BMAPPacket` (Tasks 1–2).
- Produces:
  - `enum ChannelEvent: Sendable { case bytes([UInt8]); case closed(reason: String) }`
  - `protocol ByteChannel: Sendable { var events: AsyncStream<ChannelEvent> { get }; func write(_ bytes: [UInt8]) async throws(TransportError); func close() async }`
  - `enum TransportError: Error, Equatable, Sendable { case notOpen, linkClosed(String), writeFailed(Int32), timeout(FunctionAddress), device(DeviceErrorCode, FunctionAddress), openFailed(String), unsupported(FunctionAddress) }`. `unsupported` is thrown by `FeatureContext` (Task 5) when an address is not in the capability set.
  - `enum CompletionRule: Sendable { case terminalReply; case noReply; case collect(Set<FunctionAddress>) }`. `.collect` completes on a terminal packet at the request address, gathering packets at the listed addresses. On deadline it returns the gathered packets if there are any, otherwise it throws `.timeout`.
  - `struct BMAPRequest: Sendable { var packet: BMAPPacket; var completion: CompletionRule = .terminalReply; var deadline: Duration = .seconds(2.8) }`
  - `struct BMAPResponse: Sendable { var reply: BMAPPacket?; var collected: [BMAPPacket] }`
  - `actor RequestCorrelator { init(channel: any ByteChannel); func start(); func send(_ request: BMAPRequest) async throws(TransportError) -> BMAPResponse; nonisolated let notifications: AsyncStream<BMAPPacket>; nonisolated let closed: AsyncStream<String>; func shutdown() async }`

Semantics (the algorithm the tests pin):
- Requests are strictly serialized: a FIFO queue, one in flight.
- An in-flight request completes on the first packet whose address equals the request address and whose op is terminal (`status`, `result`, `error`). `error` throws `.device(DeviceErrorCode(rawValue: payload[0] ?? 0), address)`.
- `processing` at the request address restarts the deadline once per `processing` packet, capped at 3× the original deadline.
- `.noReply` completes right after the write succeeds, with an empty response.
- Every packet that doesn't complete or feed the in-flight request is yielded on `notifications`.
- `ChannelEvent.closed` fails the in-flight request and every queued request with `.linkClosed`, yields on `closed` once, and finishes both streams.
- Cancelling the calling task removes a queued request, or fails the in-flight one with `CancellationError` mapped to `.timeout`. The next request then proceeds.

- [ ] **Step 1: Write `FakeByteChannel`.** It is an actor implementing `ByteChannel`. It records writes, `func inject(_ packets: [BMAPPacket])`, `func inject(raw: [UInt8])` and `func closeRemotely(_ reason: String)`, and takes an optional responder `@Sendable ([UInt8]) -> [BMAPPacket]` that is called on each write.

- [ ] **Step 2: Write failing tests**

```swift
@Test func completesOnMatchingStatus()          // get 2.2 → responder returns 2.2 status [80] → reply.payload == [80]
@Test func deviceErrorIsTyped()                  // responder returns 1.11 error [4] → throws .device(.unsupportedFunction, 1.11)
@Test func unmatchedPacketBecomesNotification()  // in-flight 4.5; inject 2.2 status [55] then 4.5 status → notifications yields 2.2; reply is 4.5
@Test func processingExtendsDeadline()           // deadline 0.2s; inject processing at 0.15s, status at 0.3s → succeeds
@Test func timesOutWithAddress()                 // no reply, deadline 0.1s → throws .timeout(2.2)
@Test func requestsSerializeInOrder()            // 10 concurrent sends of 1.7 with distinct payloads → writes recorded in submission order, never two in flight
@Test func noReplyCompletesAfterWrite()          // 4.2 .noReply → returns immediately, empty response
@Test func collectGathersUntilTerminal()         // 31.1 start, collect [31.6]; inject three 31.6 then 31.1 result → collected.count == 3
@Test func collectReturnsPartialOnDeadline()     // two 31.6, no terminal, deadline 0.2s → collected.count == 2, no throw
@Test func linkClosedFailsAllPending()           // one in flight, two queued, closeRemotely → all three throw .linkClosed within 50 ms
@Test func cancellationFreesQueue()              // cancel in-flight task → next queued request is written and completes
```

Each test name is followed by its scenario. Put the assertions inline exactly as described.

- [ ] **Step 3: Run `swift test --filter BoseTransportTests`.** Expected: FAIL.
- [ ] **Step 4: Implement `RequestCorrelator`.** One reader task consumes `channel.events`, feeds `BMAPFramer` and dispatches. Deadlines are raced in a task group against a `CheckedContinuation` for the in-flight slot.
- [ ] **Step 5: Run `swift test --filter BoseTransportTests`.** Expected: all pass. Repeat with `--parallel` 5 times to flush ordering flakes.
- [ ] **Step 6: Commit** with message `feat(transport): serialized request correlator with notifications and deadlines`.

---

### Task 4: RFCOMM byte channel (IOBluetooth)

**Files:**
- Create: `Sources/BoseTransport/RFCOMMByteChannel.swift`
- Test: none automated (hardware). Verified in Task 12 and by `bose-probe` in Task 11.

**Interfaces:**
- Consumes: `ByteChannel`, `ChannelEvent`, `TransportError` (Task 3).
- Produces: `final class RFCOMMByteChannel: ByteChannel, @unchecked Sendable { static func open(address: BluetoothAddress, preferredChannels: [UInt8], timeout: Duration = .seconds(8)) async throws(TransportError) -> RFCOMMByteChannel; let channelID: UInt8 }`

Requirements:
- A private `IOBluetoothThread` owns a `Thread` running `CFRunLoopRun()`, with a `CFRunLoopSource` (not a timer) keeping it alive. All IOBluetooth calls go through `perform(_:)` (`CFRunLoopPerformBlock` + `CFRunLoopWakeUp`). The doc comment states that every stored property is confined to this thread.
- Channel choice: first, the RFCOMM channel of the device's SDP record for Serial Port (UUID16 `0x1101`) via `getServiceRecord(for:)` + `getRFCOMMChannelID`. Then `preferredChannels` in order, skipping duplicates.
- Open each candidate with `openRFCOMMChannelAsync(_:withChannelID:delegate:)`. Completion arrives through `rfcommChannelOpenComplete`. Each attempt is bounded at 2.5 s by a deadline, never a spin loop.
- Do not open a baseband connection. If `!device.isConnected()`, throw `.openFailed("Headphones are not connected to this Mac.")`. The caller (Task 12) decides whether to attach.
- `rfcommChannelData` yields `.bytes` on an `AsyncStream` continuation. `rfcommChannelClosed` yields `.closed` once and finishes the stream.
- `write` performs `writeSync` on the IO thread and maps a non-success `IOReturn` to `.writeFailed(status)`.
- `close()` closes the channel and finishes the stream. It is idempotent.

- [ ] **Step 1: Implement `RFCOMMByteChannel` as specified.**
- [ ] **Step 2: Run `swift build -c release`.** Expected: success, no concurrency warnings (`-warnings-as-errors` is not required, but check for zero warnings in this file).
- [ ] **Step 3: Commit** with message `feat(transport): event-driven RFCOMM byte channel with SDP channel lookup`.

---

### Task 5: BoseKit core: capabilities, profiles, Feature protocol, context

**Files:**
- Create: `Sources/BoseKit/Core/{ProductIdentity,CapabilitySet,ProductProfile,Feature,FeatureContext,NotificationHub,Deadline}.swift`, `Sources/BoseKit/Preview/ScriptedDevice.swift`
- Test: `Tests/BoseKitTests/{FeatureContextTests,ProfileTests}.swift`

**Interfaces:**
- Consumes: `RequestCorrelator`, `BMAPRequest`, `CompletionRule`, `TransportError`, `ByteChannel` (Task 3).
- Produces:
  - `struct ProductIdentity: Hashable, Sendable, Codable { var vendorID: UInt16; var productID: UInt16; static let boseVendorID: UInt16 = 0x009E }`
  - `struct CapabilitySet: Sendable, Equatable, Codable { var addresses: Set<FunctionAddress>; var source: Source; enum Source: String, Codable { case discovered, seed, seedPlusDiscovered, sweep }; func supports(_ a: FunctionAddress) -> Bool; func supportsAll(_ s: Set<FunctionAddress>) -> Bool }`
  - `struct ProductProfile: Sendable { var identity: ProductIdentity?; var displayName: String; var preferredChannels: [UInt8]; var seedCapabilities: Set<FunctionAddress>; var eqBandNames: [Int: String]; var defaultModeNames: [Int: String]; var quirks: Set<Quirk>; enum Quirk: Sendable { case sidetoneRequiresEnableByte } }`
  - `enum ProductProfiles { static func profile(for: ProductIdentity?) -> ProductProfile; static let generic: ProductProfile; static let qcHeadphones2023: ProductProfile }`
    - `qcHeadphones2023`: identity `(0x009E, 0x4075)`, displayName "Bose QC Headphones", preferredChannels `[8, 2, 9]`, seed = every read/write address in the Byte layouts table plus `0.5`, `1.2`, `2.3`, `4.1`, `4.2`, `4.8`, `7.4`, `31.1`, `31.6`; eqBandNames `[0: "Bass", 1: "Mid", 2: "Treble"]`; defaultModeNames `[0: "Quiet", 1: "Aware", 2: "Immersion", 3: "Cinema"]`; quirks `[.sidetoneRequiresEnableByte]`.
    - `generic`: preferredChannels `[8, 2, 9]`, empty seed, same name tables, quirks `[.sidetoneRequiresEnableByte]`.
  - `struct FeatureID: Hashable, Sendable, RawRepresentable { let rawValue: String }`
  - `enum RefreshPolicy: Sendable, Equatable { case notified; case periodic(Duration); case onDemand }`
  - ```swift
    protocol Feature: Sendable {
        associatedtype State: Sendable & Equatable
        static var id: FeatureID { get }
        static var readAddresses: Set<FunctionAddress> { get }      // used for sweep + gating
        static func make(capabilities: CapabilitySet, profile: ProductProfile) -> Self?
        var refreshPolicy: RefreshPolicy { get }
        var loadPriority: Int { get }                               // lower loads first
        var notificationAddresses: Set<FunctionAddress> { get }
        func load(_ ctx: FeatureContext) async throws -> State
        func reduce(_ state: State, notification: BMAPPacket) -> State?
    }
    ```
  - `struct FeatureContext: Sendable { init(correlator: RequestCorrelator, capabilities: CapabilitySet, hub: NotificationHub); func get(_ a: FunctionAddress, _ payload: [UInt8] = [], deadline: Duration = .seconds(2.8)) async throws(TransportError) -> BMAPPacket; func setGet(_ a: FunctionAddress, _ payload: [UInt8]) async throws(TransportError) -> BMAPPacket; func start(_ a: FunctionAddress, _ payload: [UInt8], completion: CompletionRule = .terminalReply, deadline: Duration = .seconds(2.8)) async throws(TransportError) -> BMAPResponse; func readBack<T: Sendable>(_ a: FunctionAddress, _ payload: [UInt8] = [], deadline: Duration, decode: @Sendable (BMAPPacket) throws -> T, until: @Sendable (T) -> Bool) async throws(TransportError) -> T; func awaitNotification(at a: FunctionAddress, deadline: Duration, where match: @Sendable (BMAPPacket) -> Bool) async throws(TransportError) -> BMAPPacket }`
    - Every method throws `.unsupported(a)` without writing when `!capabilities.supports(a)`.
    - `readBack` backs off at 200 ms, 400 ms, 800 ms, 800 ms… until the deadline. It returns the last value when `until` holds, and throws `.timeout(a)` otherwise.
  - `actor NotificationHub { func publish(_ p: BMAPPacket); func next(at: FunctionAddress, deadline: Duration, where: @Sendable (BMAPPacket) -> Bool) async throws(TransportError) -> BMAPPacket; func stream() -> AsyncStream<BMAPPacket> }`
  - `func withDeadline<T: Sendable>(_ d: Duration, address: FunctionAddress, _ body: @Sendable () async throws -> T) async throws -> T`
  - `actor ScriptedDevice: ByteChannel { init(handlers: [FunctionAddress: @Sendable (BMAPPacket) -> [BMAPPacket]]); func emit(_ p: BMAPPacket); func closeRemotely(); var writes: [BMAPPacket] }`. It answers each written packet with its handler. With no handler it answers `error [4]` (unsupportedFunction).

- [ ] **Step 1: Write failing tests**

```swift
@Test func contextRefusesUnsupportedAddress() async {
    // capabilities {2.2}; get(1.7) → throws .unsupported(1.7); ScriptedDevice.writes is empty
}
@Test func readBackStopsWhenConditionHolds() async throws {
    // handler for 4.5 returns connected=false twice then true; readBack until connected → true, writes.count == 3
}
@Test func readBackTimesOut() async {
    // always false, deadline 0.5s → throws .timeout(4.5)
}
@Test func awaitNotificationMatches() async throws {
    // awaitNotification(at: 2.2) then device.emit(2.2 status [42]) → payload [42]
}
@Test func profileLookup() {
    #expect(ProductProfiles.profile(for: .init(vendorID: 0x009E, productID: 0x4075)).displayName == "Bose QC Headphones")
    #expect(ProductProfiles.profile(for: nil).seedCapabilities.isEmpty)
}
```

- [ ] **Step 2: Run `swift test --filter BoseKitTests`.** Expected: FAIL.
- [ ] **Step 3: Implement the types under Interfaces.**
- [ ] **Step 4: Run `swift test --filter BoseKitTests`.** Expected: pass.
- [ ] **Step 5: Commit** with message `feat(kit): capability set, product profiles, Feature protocol and FeatureContext`.

---

### Task 6: Capability resolution, ProductInfo, Battery, AudioSource

**Files:**
- Create: `Sources/BoseKit/Core/CapabilityResolver.swift`, `Sources/BoseKit/Features/{ProductInfo,Battery,AudioSource,FeatureRegistry}.swift`
- Test: `Tests/BoseKitTests/{CapabilityResolverTests,ProductInfoTests,BatteryTests,AudioSourceTests}.swift`

**Interfaces:**
- Consumes: Task 5 types.
- Produces:
  - `enum CapabilityResolver { static func resolve(correlator: RequestCorrelator, profile: ProductProfile, knownProduct: Bool, sweepAddresses: Set<FunctionAddress>) async -> CapabilitySet }`. Order:
    1. Try the function-block listing: `get 0.2`. Interpret the payload as a little-endian bitmask of supported fblocks (bit *n* of byte *n/8* = fblock *n*). For each supported fblock *b* ≠ 3, `get b.1` and interpret its payload the same way as a function bitmask. This format is **unverified**. Isolate it in `FunctionBlockListing.decode(_:) throws -> Set<UInt8>` so the probe checkpoint can correct it.
    2. Known product: result = seed ∪ discovered (`.seedPlusDiscovered`, or `.seed` if discovery fails). This deliberately takes the union instead of the spec's "discovery overrides seed", so an unverified decoder cannot remove parity features.
    3. Unknown product with no discovery: `get` every address in `sweepAddresses` that has a non-write read form. Any non-error reply counts as supported (`.sweep`).
    Resolver reads bypass `FeatureContext` gating: they use the correlator directly and are only `get`.
  - `struct ProductInfo: Feature`. State `{ name: String; firmware: String }`. Reads `1.2`, `0.5`. Policy `.onDemand`, priority 0.
  - `struct Battery: Feature`. State `{ percent: Int; charging: Bool }`. Reads `2.2` (required) and `2.3` (optional; charging = false if unsupported). Policy `.periodic(.seconds(60))`, priority 0. Notifications at `2.2` and `2.3` update the state.
  - `struct AudioSource: Feature`. State `{ kind: Kind; activeAddress: BluetoothAddress? }`, `enum Kind: Int { case none, bluetooth, auxiliary }`. Reads `5.1`. Policy `.onDemand`, priority 1. Notifications at `5.1`.
  - `enum FeatureRegistry { static let all: [any Feature.Type] }`. In this task: `[ProductInfo.self, Battery.self, AudioSource.self]`. Later tasks append.

- [ ] **Step 1: Write failing tests**

```swift
@Test func knownProductUnionsSeedWhenListingFails()   // 0.2 → error; result.addresses == qc seed; source == .seed
@Test func knownProductAddsDiscovered()               // 0.2 → bitmask with fblock 21; 21.1 → bitmask bit 5 → contains 21.5 and seed; source == .seedPlusDiscovered
@Test func neverQueriesFirmwareBlock()                // 0.2 bitmask has fblock 3 → ScriptedDevice.writes has no 3.x
@Test func unknownProductSweeps()                     // generic profile, 0.2 error, device answers 2.2 only → addresses == {2.2}, source == .sweep
@Test func batteryDecodes()                           // 2.2 [77], 2.3 [1] → State(percent: 77, charging: true)
@Test func batteryWithoutChargingAddress()            // caps lack 2.3 → charging false, no 2.3 write
@Test func batteryNotificationUpdates()               // reduce(state, 2.2 status [50]) → percent 50
@Test func sourceDecodesBluetoothMAC()                // 5.1 [0,0,1, 0x04,0x2E,0xC1,0x4E,0x77,0x3D] → .bluetooth, "04:2E:C1:4E:77:3D"
@Test func sourceShortPayloadIsNone()                 // 5.1 [0,0] → .none, nil
@Test func productInfoTrimsName()                     // 1.2 [0x01,0x51,0x43,0x00,0x58] → name "QC"; 0.5 "1.0.6\n" (UTF-8) → firmware "1.0.6"
```

- [ ] **Step 2: Run `swift test --filter BoseKitTests`.** Expected: FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run `swift test --filter BoseKitTests`.** Expected: pass.
- [ ] **Step 5: Commit** with message `feat(kit): capability resolution and product info, battery, source features`.

---

### Task 7: NoiseModes feature

**Files:**
- Create: `Sources/BoseKit/Features/NoiseModes.swift`. Modify `FeatureRegistry.swift`.
- Test: `Tests/BoseKitTests/NoiseModesTests.swift`

**Interfaces:**
- Produces: `struct NoiseModes: Feature`. State `{ modes: [Mode]; current: Int? }`, `struct Mode: Identifiable, Equatable, Sendable { let index: Int; var name: String; var cncLevel: Int }`. Requires `31.3`. The mode list comes from `31.1` start with `.collect([31.6])` and a 2.8 s deadline. If no records decode, fall back to the profile's `defaultModeNames` for indices 0 and 1 with CNC 0 and 10. Policy `.onDemand`, priority 0, notifications at `31.3`.
  - `func select(_ index: Int, ctx: FeatureContext) async throws -> Int?` sends `31.3` start `[index, 0]` with a 3.0 s deadline, then `readBack(31.3, until: == index, deadline: 1.5 s)`. Returns the confirmed current mode.

- [ ] **Step 1: Write failing tests**

```swift
@Test func parsesModeRecords()           // two 31.6 records (48 bytes) names "Quiet","Aware", cnc at [38] → modes sorted by index
@Test func cncOffsetForShortRecords()    // 44-byte record → cnc read from [42]
@Test func modeRecordTooShortIsSkipped() // 30-byte record skipped, other record kept
@Test func emptyNameAboveOneSkipped()    // index 2 with empty name → skipped; index 1 empty → "Aware" from profile
@Test func fallsBackToProfileNames()     // 31.1 → error → modes == Quiet(0,cnc0), Aware(1,cnc10)
@Test func currentFFIsNil()              // 31.3 [0xFF] → current nil
@Test func selectConfirmsByReadBack()    // select(1): 31.3 start ok, 31.3 get returns 0 then 1 → returns 1
@Test func modeNotificationUpdates()     // reduce with 31.3 status [1] → current 1
```

- [ ] **Steps 2–4:** run (expect FAIL), implement, run (expect PASS).
- [ ] **Step 5: Commit** with message `feat(kit): noise modes feature`.

---

### Task 8: Equalizer, Sidetone, Multipoint, PairingMode, Power

**Files:**
- Create: `Sources/BoseKit/Features/{Equalizer,Sidetone,Multipoint,PairingMode,Power}.swift`. Modify `FeatureRegistry.swift`.
- Test: `Tests/BoseKitTests/{EqualizerTests,SimpleSettingsTests}.swift`

**Interfaces:**
- Produces:
  - `struct Equalizer: Feature`. State `{ bands: [Band] }`, `struct Band: Identifiable, Equatable, Sendable { let id: Int; var name: String; var range: ClosedRange<Int>; var value: Int }`. The name comes from `profile.eqBandNames[id] ?? "Band \(id)"`. Requires `1.7`. Priority 2, `.onDemand`.
    - `func set(band: Int, to value: Int, ctx:) async throws -> State` clamps to the range, sends setGet, and decodes the state from the setGet reply if it parses. Otherwise it re-gets.
    - Coalescing: `actor EQWriteCoalescer { func submit(band: Int, value: Int, send: @Sendable (Int, Int) async throws -> Void) async throws }`. While a write for a band is in flight, newer submissions for that band replace the pending value. Only the latest is sent after the in-flight write completes.
  - `struct Sidetone: Feature`. State `{ level: Int }`. Requires `1.11`. `set(_ level:)` sends `[0x01, level]` when the quirk `.sidetoneRequiresEnableByte` is set, otherwise `[level]`. Priority 2.
  - `struct Multipoint: Feature`. State `{ enabled: Bool }`. Requires `1.10`. `set(_:)` sends setGet and decodes the reply. Priority 1.
  - `struct PairingMode: Feature`. State `{ active: Bool }` (initially false, no read). Requires `4.8`. `enter(ctx:)` sends `4.8` start `[0x01]` and returns `active: true`. `readAddresses` is empty, so it never appears in a sweep.
  - `struct Power: Feature`. State is `Void`-like (`struct State: Equatable {}`). Requires `7.4`. `powerOff(ctx:)` sends `7.4` start `[0x00]` `.noReply`.

- [ ] **Step 1: Write failing tests**

```swift
@Test func eqParsesGroupsSkippingInvalid()   // [-10,10,0,0, 5,5,0,1, -10,10,3,2] → bands ids [0,2], values [0,3], names Bass, Treble
@Test func eqSetClampsAndEncodes()           // set(band 0, to 15) → write payload [10, 0]
@Test func eqSetEncodesNegative()            // set(band 1, to -4) → payload [0xFC, 1]
@Test func eqCoalescesRapidSets()            // submit 10 values for band 0 while first write held 100ms → ≤ 2 writes, last write value == 10th value
@Test func sidetoneUsesEnableByte()          // payload [1, 2]
@Test func multipointDecodesBit()            // 1.10 [0x02] → true; [0x01] → false
@Test func powerOffSendsNoReply()            // 7.4 write recorded, call returns without device reply
@Test func pairingModeEnter()                // 4.8 start [1] status → active true
```

- [ ] **Steps 2–4:** run (expect FAIL), implement, run (expect PASS).
- [ ] **Step 5: Commit** with message `feat(kit): equalizer, sidetone, multipoint, pairing, power features`.

---

### Task 9: PairedDevices feature and PeerSwitchPolicy

**Files:**
- Create: `Sources/BoseKit/Features/PairedDevices.swift`, `Sources/BoseKit/Policy/PeerSwitchPolicy.swift`. Modify `FeatureRegistry.swift`.
- Test: `Tests/BoseKitTests/{PairedDevicesTests,PeerSwitchPolicyTests}.swift`

**Interfaces:**
- Produces:
  - `struct Peer: Identifiable, Equatable, Sendable { let address: BluetoothAddress; var name: String?; var connected: Bool; var isLocal: Bool; var isBoseProduct: Bool; var id: BluetoothAddress { address } }`. `name` is nil when empty or equal to the MAC string.
  - `struct PairedDevices: Feature`. State `{ peers: [Peer] }`, sorted local first, then connected, then by name (case-insensitive), with unnamed last. Requires `4.4`, `4.5`. Policy `.periodic(.seconds(60))`, priority 3. `notificationAddresses` = {`4.4`, `4.5`}; `reduce` always returns nil, so the session reloads the feature (Task 10 rule).
    - `connect(_ peer: Peer, ctx:) async throws -> State` sends `4.1` start `[0x00]+mac` with a 4.0 s deadline. An error op throws the device error. Then `readBack(4.5, mac, until: connected, deadline: 7 s)`, then reload.
    - `disconnect(_ peer: Peer, ctx:) async throws -> State` sends `4.2` start `mac` `.noReply`, then `readBack(4.5, until: !connected, deadline: 5 s)`, then reload. Not used for the local peer.
  - `enum PeerSwitchPolicy { struct Input { var peers: [Peer]; var target: Peer; var macAudioActive: Bool; var askUser: Bool }; enum Decision: Equatable { case connectDirectly; case dropThenConnect(drop: Peer); case askUser(candidates: [Peer]) }; static func decide(_ input: Input) -> Decision }`
    - Audio slots in use = peers where `connected && !isLocal`, plus the local peer if `macAudioActive`. Capacity is 2.
    - Under capacity → `.connectDirectly`.
    - At capacity and `askUser` → `.askUser(candidates: slot holders excluding target)`.
    - At capacity otherwise → drop the first non-local slot holder, else the first slot holder.

- [ ] **Step 1: Write failing tests**

```swift
@Test func parsesPeerListSkippingZero()       // 4.4 [0x02, six bytes A, six zero bytes, six bytes B] → [A, B]
@Test func parsesPeerInfoFlags()              // flags 0x03, name at [9] "MacBook" → connected, local, name "MacBook"
@Test func boseProductNameOffset()            // flags 0x04, name at [10]
@Test func shortPeerInfoYieldsUnnamedPeer()   // 4.5 reply 5 bytes → Peer(name: nil, connected: false)
@Test func peerSortOrder()                    // local, connected iPhone, unnamed, "aPad" → local, iPhone, aPad, unnamed
@Test func connectWaitsForConnectedFlag()     // 4.5 returns disconnected twice then connected → succeeds, writes include 4.1 once
@Test func connectDeviceErrorSurfaces()       // 4.1 → error [8] → throws .device(.temporaryFailure, 4.1)
@Test func policyUnderCapacity()              // 1 slot used → .connectDirectly
@Test func policyDropsNonLocal()              // iPhone + Mac audio, target iPad, askUser false → .dropThenConnect(iPhone)
@Test func policyAsks()                       // same, askUser true → .askUser([Mac, iPhone]) excluding target
@Test func policyMacAudioInactiveNotCounted() // iPhone connected, local peer present but macAudioActive false → .connectDirectly
```

- [ ] **Steps 2–4:** run (expect FAIL), implement, run (expect PASS).
- [ ] **Step 5: Commit** with message `feat(kit): paired devices feature and peer switch policy`.

---

### Task 10: DeviceSession, snapshot, refresh scheduling

**Files:**
- Create: `Sources/BoseKit/Session/{DeviceSession,DeviceSnapshot,RefreshScheduler}.swift`, `Sources/BoseKit/Preview/PreviewFixtures.swift`
- Test: `Tests/BoseKitTests/DeviceSessionTests.swift`

**Interfaces:**
- Consumes: everything in Tasks 3–9.
- Produces:
  - `struct DeviceSnapshot: Sendable, Equatable { var phase: Phase; var identity: ProductIdentity?; var profileName: String; var capabilities: CapabilitySet?; subscript<F: Feature>(_ f: F.Type) -> F.State? { get }; enum Phase: Equatable, Sendable { case connecting, discovering, ready, closed(reason: String) } }`. Feature states are stored as `[FeatureID: any Sendable & Equatable]`, with equality done by an erased comparator stored alongside.
  - `actor DeviceSession { init(channel: any ByteChannel, identity: ProductIdentity?); nonisolated let snapshots: AsyncStream<DeviceSnapshot>; func run() async; func refresh(_ ids: Set<FeatureID>? = nil) async; func setWatching(_ watching: Bool) async; func perform<F: Feature>(_ type: F.Type, _ op: @Sendable (F, FeatureContext, F.State) async throws -> F.State) async throws; func close() async }`
    - `run()`: phase `.connecting` → start correlator → `.discovering` → `CapabilityResolver.resolve(sweepAddresses: union of FeatureRegistry.all readAddresses)` → instantiate every type in `FeatureRegistry.all` whose `make` returns non-nil → load features ordered by `loadPriority`, publishing a snapshot after each load → `.ready`.
    - A feature whose load throws `.device(.unsupportedBlock | .unsupportedFunction | .operatorNotSupported, _)` or `.unsupported` is removed from the session. Other load errors keep the feature with no state, and it is retried on the next refresh.
    - Notifications: the correlator stream goes to the `NotificationHub`, then to each feature whose `notificationAddresses` contains the address. If `reduce` returns a new state, publish. If it returns nil and the feature declares the address, reload that feature.
    - `RefreshScheduler` runs `.periodic` features at their interval only while `watching` is true, with one exception: `Battery` also runs while `menuBarBatteryVisible` is true. Expose `func setMenuBarBatteryVisible(_ visible: Bool) async`. `refresh(nil)` reloads every `.onDemand` and `.periodic` feature.
    - A correlator `closed` event → phase `.closed(reason)`, scheduler stops, and the snapshot stream finishes.
    - `perform` throws `TransportError.unsupported` if the feature isn't active. On success it stores and publishes the returned state.
  - `enum PreviewFixtures { static func qcHeadphones() -> ScriptedDevice }`: the full QC Headphones script (values from v1.1.4's `loadDemoState`: battery 30, modes Quiet/Aware, current 0, EQ three bands −10…10 at 0, multipoint on, peers MacBook Air (local), Anmol iPhone (connected, active source), aPad, unnamed `00:16:A4:D0:41:BE`).

- [ ] **Step 1: Write failing tests**

```swift
@Test func reachesReadyWithAllFixtureFeatures()      // PreviewFixtures.qcHeadphones → final snapshot .ready; snapshot[F.self] != nil for every F in FeatureRegistry.all (Power → State(), PairingMode → active false)
@Test func batteryAndModesPublishBeforePeers()       // record snapshot order: Battery and NoiseModes states appear in an earlier snapshot than PairedDevices
@Test func featureLoadErrorDropsOnlyThatFeature()    // fixture with 1.11 → error [4] → Sidetone state nil and feature inactive; phase .ready
@Test func notificationUpdatesBattery()              // after ready, device.emit(2.2 status [12]) → next snapshot battery 12
@Test func linkLossClosesSession()                   // device.closeRemotely() → phase .closed, stream finishes within 100 ms
@Test func performUnsupportedThrows()                // fixture without 7.4 → perform(Power.self) throws .unsupported
@Test func periodicRefreshOnlyWhileWatching()        // use a 50 ms test interval override; not watching → no 2.2 reads after ready; watching → ≥ 2 reads in 150 ms
```

`RefreshScheduler` takes an injectable interval scale (`intervalOverride: Duration?`) for tests.

- [ ] **Steps 2–4:** run (expect FAIL), implement, run (expect PASS). Run `swift test --filter BoseKitTests` 5× to check for flakes.
- [ ] **Step 5: Commit** with message `feat(kit): device session with discovery, notifications and refresh scheduling`.

---

### Task 11: BoseSystem layer and `bose-probe` — **owner checkpoint**

**Files:**
- Create: `Sources/BoseSystem/{PairedHeadphonesLocator,DeviceIDRecord,BluetoothConnectionObserver,AudioRouteObserver,Preferences,LoginItem,Log}.swift`, `Sources/bose-probe/main.swift`
- Test: `Tests/BoseSystemTests/PreferencesTests.swift` (against a throwaway `UserDefaults(suiteName:)`), `Tests/BoseSystemTests/FileLogSinkTests.swift`

**Interfaces:**
- Produces:
  - `struct PairedHeadphones: Sendable, Equatable, Identifiable { let address: BluetoothAddress; var name: String; var connected: Bool; var identity: ProductIdentity?; var id: BluetoothAddress { address } }`
  - `enum PairedHeadphonesLocator { static func find() async -> [PairedHeadphones] }`. Runs `IOBluetoothDevice.pairedDevices()` on a detached task. A device is Bose when `DeviceIDRecord.identity(of:)?.vendorID == 0x009E`. Only if no PnP record exists does it fall back to the name containing "bose" or "quietcomfort", logged as a fallback. Sorted connected first, then by name.
  - `enum DeviceIDRecord { static func identity(of device: IOBluetoothDevice) -> ProductIdentity? }`. SDP service UUID16 `0x1200`, attributes `0x0201` (vendor) and `0x0202` (product).
  - `final class BluetoothConnectionObserver: Sendable` wraps `IOBluetoothDevice.register(forConnectNotifications:selector:)` and per-device `register(forDisconnectNotification:)`. It exposes `events: AsyncStream<Event>`, `enum Event { case connected(BluetoothAddress), disconnected(BluetoothAddress) }`.
  - `final class AudioRouteObserver: Sendable` uses a CoreAudio `kAudioHardwarePropertyDevices` listener only, with no timer. `func isOutputAvailable(for address: BluetoothAddress) -> Bool` matches the address against the device's `kAudioDevicePropertyDeviceUID` (Bluetooth UIDs embed the MAC, compared case-insensitively with `-` or `:`). Name match is only a logged fallback. Also `changes: AsyncStream<Void>` and `func waitUntil(available: Bool, for address:, deadline: Duration) async -> Bool`.
  - `@MainActor @Observable final class Preferences { init(defaults: UserDefaults = .standard); var showBatteryInMenuBar: Bool; var confirmBeforeSwitch: Bool; var hasCompletedOnboarding: Bool; var showUnnamedDevices: Bool }`, with the keys and defaults from Global Constraints.
  - `enum LoginItem { static var isEnabled: Bool; static func setEnabled(_:) throws }`
  - `enum Log { static let transport, session, ui, system: Logger; static func feature(_ id: FeatureID) -> Logger; static let file: FileLogSink }`. `final class FileLogSink: Sendable { init(url: URL, maxBytes: Int = 1_000_000); func write(_ line: String); func tail(_ lines: Int) -> [String] }`. On overflow it rotates to `BoseBuddy.log.1`. `Log` writes to both os_log and the file. `RequestCorrelator` packet hex dumps go to `Log.transport` at `.debug` only. Add `logger: Logger = Logger(.disabled)` (from `os`) to `RequestCorrelator.init` and `DeviceSession.init`; the app passes `Log.transport` / `Log.session`.
  - `bose-probe` subcommands:
    - `bose-probe list`: paired headphones with identity.
    - `bose-probe dump [--out path]`: connect to the first connected Bose headphones and run `CapabilityResolver`. For **every** fblock 0…31 except 3, and every function 0…31, send `get` and record the operator plus payload hex. Write JSON `{identity, firmware, capabilitySource, discoveryRaw: {"0.2": hex, "b.1": hex…}, responses: {"f.n": {op, payload}}}`. Read-only: it sends nothing but `get`.
    - `bose-probe get <f.n> [hex]`: a single raw get.

- [ ] **Step 1: Write failing tests** (`preferencesDefaultsMatchLegacy`, `preferencesPersist`, `fileSinkRotatesAtCap`, `fileSinkTail`).
- [ ] **Step 2: Run them.** Expected: FAIL.
- [ ] **Step 3: Implement the BoseSystem types and `bose-probe`.**
- [ ] **Step 4: Run `swift test`** (expected: all pass) and `swift build -c release --product bose-probe` (expected: success).
- [ ] **Step 5: Commit** with message `feat(system): bluetooth/audio observers, prefs, logging, bose-probe`.
- [ ] **Step 6: OWNER CHECKPOINT.** Stop and ask the owner to run, with the QC Headphones connected:
  `swift run -c release bose-probe list` and `swift run -c release bose-probe dump --out docs/devices/0x4075.json`.
  Then:
  1. Fix `FunctionBlockListing.decode` if `discoveryRaw` shows a different format, and add a test using the captured bytes.
  2. Add captured payloads for every parity feature as fixtures in `Tests/BoseKitTests/Fixtures/0x4075/`, plus one test per feature decoding them.
  3. Record which addresses produced unsolicited packets during the dump (if any). Set each feature's `refreshPolicy` to `.notified` only where evidence supports it.
  4. Commit `docs/devices/0x4075.json` and the fixtures, with message `test(kit): QC Headphones captures from bose-probe`.
  If the owner can't run it now, continue to Task 12 and do this step before Task 14.

---

### Task 12: AppModel and ConnectionCoordinator

**Files:**
- Create: `Sources/BoseBuddyCore/{AppModel,ConnectionCoordinator,UserMessage,LiveHeadphoneEnvironment}.swift`
- Test: `Tests/BoseBuddyTests/{ConnectionCoordinatorTests,AppModelTests,UserMessageTests}.swift`

**Interfaces:**
- Consumes: `DeviceSession`, `DeviceSnapshot`, all feature types, `PeerSwitchPolicy`, BoseSystem types.
- Produces:
  - `protocol HeadphoneEnvironment: Sendable { func pairedHeadphones() async -> [PairedHeadphones]; var connectionEvents: AsyncStream<BluetoothConnectionObserver.Event> { get }; var wakeEvents: AsyncStream<Void> { get }; func audioAvailable(for: BluetoothAddress) -> Bool; func openChannel(for: PairedHeadphones, profile: ProductProfile) async throws(TransportError) -> any ByteChannel }`. There's a live implementation and a test fake.
  - `@MainActor @Observable final class ConnectionCoordinator { enum State: Equatable { case idle, attaching(BluetoothAddress), attached(BluetoothAddress), failed(UserMessage) }; private(set) var state: State; private(set) var session: DeviceSession?; init(environment: any HeadphoneEnvironment); func start(); func userRequestedConnect() async; func detach() }`. Rules (spec §10.3):
    - Auto-attach to the first paired Bose device only when it is `connected` or `audioAvailable(for:)` is true. Triggers: `start()`, a `.connected` event, a wake event.
    - Never retry on failure or link loss. After `.closed` → `.idle`, and wait for the next trigger or `userRequestedConnect()`.
    - `userRequestedConnect()` attaches to the first connected device, otherwise the first device with audio, otherwise it fails with `.headphonesNotConnected`.
  - `enum PendingAction: Equatable { case mode, eq(band: Int), sidetone, multipoint, pairing, peer(BluetoothAddress), macAudio, power }`
  - `@MainActor @Observable final class AppModel { init(preferences: Preferences, coordinator: ConnectionCoordinator, environment: any HeadphoneEnvironment); private(set) var snapshot: DeviceSnapshot?; private(set) var pending: Set<PendingAction>; private(set) var message: UserMessage?; private(set) var macAudioAvailable: Bool; var pendingSwitch: PeerSwitchPrompt?; func popoverOpened(); func popoverClosed(); func selectMode(_ index: Int); func setEQ(band: Int, value: Int); func setSidetone(_:); func setMultipoint(_:); func enterPairingMode(); func connect(_ peer: Peer); func disconnect(_ peer: Peer); func confirmSwitch(dropping: Peer); func cancelSwitch(); func powerOff(); func dismissMessage(); func copyDiagnostics() -> String }`
    - `connect(local peer)`: user-initiated CONNECT 4.1 to the local MAC, then `AudioRouteObserver.waitUntil(available: true, deadline: 5 s)`. On failure: `.macAudioDidNotAppear`.
    - `disconnect(local peer)`: 4.2 to the local MAC, then wait for the audio to disappear (5 s).
    - `connect(peer)` runs `PeerSwitchPolicy.decide` with `askUser: preferences.confirmBeforeSwitch`.
    - `popoverOpened` → `session.setWatching(true)` + `refresh()`. `popoverClosed` → `setWatching(false)`, clear `pendingSwitch`.
    - `copyDiagnostics()`: identity, firmware, capability source and addresses, plus `Log.file.tail(200)`.
  - `struct PeerSwitchPrompt: Identifiable, Equatable { let target: Peer; let candidates: [Peer] }`
  - `enum UserMessage: Equatable { case headphonesNotConnected, channelOpenFailed, linkLost, macAudioDidNotAppear, macAudioDidNotDisconnect, peerUnavailable(String), peerNoAnswer(String), peerNotPaired(String), headphonesBusy, couldNotDisconnect(String), loginItemFailed(String), generic(String); var text: String; static func from(_ error: Error, peerName: String?) -> UserMessage }`. Copy is carried over verbatim from v1.1.4 (`Legacy/Bose/BoseController.swift` `connectMessage` and the inline strings). Device codes 7 → `peerUnavailable`, 8 → `peerNoAnswer`, 11 → `peerNotPaired`, 12 → `headphonesBusy`.

- [ ] **Step 1: Write failing tests**

```swift
@Test func autoAttachesOnlyWhenConnected()        // env: paired device connected=false, audio false → start() → state .idle, openChannel never called
@Test func attachesOnConnectEvent()               // then emit .connected(addr) → .attached
@Test func noRetryAfterLinkLoss()                 // attached, ScriptedDevice.closeRemotely → .idle; openChannel call count stays 1 for 500 ms
@Test func reattachesOnWake()                     // after loss, device connected, emit wake → openChannel count 2
@Test func manualConnectWithoutDevice()           // no paired devices → .failed(.headphonesNotConnected)
@Test func neverConnectsMacAudioAutomatically()   // full attach + ready → ScriptedDevice.writes contains no 4.1 with local MAC
@Test func askUserPromptWhenFull()                // confirmBeforeSwitch true, 2 slots full → pendingSwitch.candidates matches policy
@Test func userMessageMapping()                   // .device(.temporaryFailure, 4.1), peer "iPad" → .peerNoAnswer("iPad") with legacy text
```

- [ ] **Steps 2–4:** run (expect FAIL), implement, run (expect PASS).
- [ ] **Step 5: Commit** with message `feat(app): AppModel and ConnectionCoordinator with attach rules`.

---

### Task 13: App shell and views with baseline Liquid Glass

**Files:**
- Create: `Sources/BoseBuddy/{main,AppDelegate,StatusItemController}.swift`, `Sources/BoseBuddyCore/Views/*.swift`
- Test: `Tests/BoseBuddyTests/ViewSmokeTests.swift`. Instantiate `PopoverView` with an `AppModel` backed by `PreviewFixtures.qcHeadphones()` and render it with `ImageRenderer`. Assert a non-nil image of 360 pt width.

**Interfaces:**
- Consumes: `AppModel`, `Preferences`, `PendingAction`, `UserMessage`, feature states via `snapshot[Battery.self]` and so on.
- Produces: the running app.

Requirements:
- `main.swift`: `NSApplication` with `.accessory` activation policy. The only launch flag is `--snapshot <path>` (renders `PopoverView` against `PreviewFixtures` to PNG, then exits). All other legacy flags are gone.
- `StatusItemController`: template `MenuIcon`. Title ` NN%` when `showBatteryInMenuBar` and battery is known. `appearsDisabled` when not attached. It observes `AppModel` via `withObservationTracking`. Combine is not used.
- `NSPopover` `.transient`, 360 pt wide, height fits content (max 600). The hosting controller is created once and kept, not torn down on close.
- `Glass.swift`: `extension View { func glassCard() -> some View }` = `.padding(12).glassEffect(.regular, in: .rect(cornerRadius: 16))`. Section groups go inside `GlassEffectContainer`. Buttons use `.buttonStyle(.glass)`, and the primary Connect button uses `.glassProminent`. No custom background colors behind the glass.
- Sections appear only when their feature state exists: Header (name, status dot, battery/charging), Banners (message, pairing mode), Devices (`PeerRow` per peer, multipoint toggle if `Multipoint` is present, `SwitchPrompt`, unnamed devices hidden unless `showUnnamedDevices`), Modes, Sound (EQ sliders + sidetone picker Off/Low/Medium/High = 0…3), Footer with firmware text.
- `SettingsMenu`: Refresh, Reconnect, Enter pairing mode, Show battery in menu bar, Ask which device to disconnect, Show unnamed devices, Launch at login, Copy diagnostics, Setup Guide…, Open Bluetooth Settings, Power off headphones… (with confirmation alert, legacy copy), Quit.
- Progress indicators come from `model.pending`.
- `OnboardingView`: port `Legacy/UI/OnboardingView.swift` content and copy. Replace `BoseController` with `AppModel` + `ConnectionCoordinator`. Apply `glassCard()`. Keep the window shown on first launch until `hasCompletedOnboarding`.
- Accessibility: every icon-only button has an `accessibilityLabel`. Battery has an accessibility value "NN percent, charging".

- [ ] **Step 1: Write the failing smoke test.** Run it. Expected: FAIL (views undefined).
- [ ] **Step 2: Implement the shell and views.**
- [ ] **Step 3: Run `swift test`** (expected: all pass). Then `swift run BoseBuddy --snapshot /tmp/bb.png` and open the PNG (expected: every section rendered with glass).
- [ ] **Step 4: Commit** with message `feat(app): status item, popover and onboarding with Liquid Glass baseline`.

---

### Task 14: Build, packaging, CI, docs, legacy removal

**Files:**
- Modify: `build.sh`, `Makefile`, `package.sh` (no change expected beyond verifying), `Resources/Info.plist`, `.github/workflows/build.yml`, `README.md`, `INSTALL.md`, `CHANGELOG.md`
- Create: `docs/hardware-checklist.md`
- Delete: `Legacy/`

Requirements:
- `build.sh`: `swift build -c release --arch arm64 --arch x86_64 --product BoseBuddy`. Copy `.build/apple/Products/Release/BoseBuddy` into the bundle, keep the existing resource copy and the codesign lines verbatim, and print `lipo -info`.
- `Info.plist`: `LSMinimumSystemVersion` 26.0. Bump `CFBundleShortVersionString` to `2.0.0`.
- `Makefile`: `build`, `run`, `install`, `package`, `clean` unchanged in behavior. Add `test: swift test` and `probe: swift run -c release bose-probe dump --out docs/devices/probe-$$(date +%s).json`. Remove `selftest`.
- CI: `runs-on: macos-26`. Steps: `swift test`, `make build`, `make package`, upload.
- README/INSTALL: macOS 26+, new architecture paragraph, `make test` / `make probe`. CHANGELOG `2.0.0` entry listing the removed hacks and the behavior kept.
- `docs/hardware-checklist.md`: numbered manual checks:
  1. Launch with headphones connected → attaches without changing audio.
  2. Battery and charging.
  3. Every mode.
  4. Each EQ band at the extremes; rapid drag.
  5. Sidetone levels.
  6. Multipoint off/on.
  7. Connect and disconnect each peer.
  8. Third device with both slots full: auto-drop, and the ask prompt.
  9. Connect/disconnect Mac audio.
  10. Pairing mode.
  11. Walk out of range → Disconnected, then come back → reattaches.
  12. Sleep/wake.
  13. Power off.
  14. Copy diagnostics.

- [ ] **Step 1: Make the build and config changes, then delete `Legacy/`.**
- [ ] **Step 2: Run `swift test`** (expected: all pass). Run `make build` (expected: `lipo -info` lists `x86_64 arm64`, and `codesign -d -r-` shows `identifier "com.bosebuddy.app"`). Run `make package` (expected: zip and dmg in `dist/release/`).
- [ ] **Step 3: Run `grep -rn "RunLoop.current.run\|beginActivity\|Thread.sleep" Sources`.** Expected: no matches. Run `grep -rn "Task.sleep" Sources` and confirm each hit is one of the three allowed uses in Global Constraints.
- [ ] **Step 4: Commit** with message `build: SwiftPM universal build, macOS 26, CI, docs; remove legacy sources`.
- [ ] **Step 5: Ask the owner to run `docs/hardware-checklist.md`** on the QC Headphones and report any failures before merging.
