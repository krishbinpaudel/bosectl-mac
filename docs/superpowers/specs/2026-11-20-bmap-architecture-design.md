# BoseBuddy architecture rebuild — design

Date: 2026-11-20
Status: draft, awaiting owner approval

## 1. Intent

BoseBuddy is a menu bar app that controls Bose headphones over the Mac's
existing Bluetooth pairing. It works, but it has grown by accretion: the
transport busy-waits, replies are not correlated to requests, unsolicited
device notifications are lost, state is confirmed by sleep-and-reread loops,
and one 1,100-line `@MainActor` class owns protocol, policy, persistence,
demo data and test harnesses.

The owner wants:

1. **Stability** — no flaky behaviour, no timing-dependent hacks.
2. **Every feature the headphones expose**, starting with the owner's own
   device, the **Bose QuietComfort Headphones (2023, product ID `0x4075`,
   codename `prince`)**.
3. **Extensibility** — adding a feature or a future Bose product must be a
   local change, not surgery on a central object.
4. **Systems-engineering code quality** — clear layers, explicit ownership,
   explicit concurrency, typed errors, tests at every layer that can be
   tested without hardware.
5. **macOS Liquid Glass UI** using `glassEffect`. *The visual design itself is
   deferred to a later round;* this rebuild must leave the UI layer cleanly
   separable so it can be redesigned without touching the layers beneath.

## 2. Goals, non-goals, anti-goals

**Goals**
- A layered Swift package where protocol, transport, device logic and UI are
  separate modules with one-way dependencies.
- Runtime capability discovery: the app asks the device what it supports and
  only exposes those features.
- Feature parity with today (battery/charging, noise modes, EQ, sidetone,
  multipoint, paired-device list, connect/disconnect/switch peers, Mac audio
  connect/disconnect, pairing mode, power off, product name, firmware,
  launch at login, menu bar battery, "ask which device to drop").
- New features reachable on the QC Headphones, subject to discovery (see §7).
- A hardware probe tool that dumps everything the connected device supports,
  so the feature catalogue is built from evidence, not guesses.
- Unit tests for the codec, framer, correlator, every feature's
  encode/decode, and the device session against a scripted fake transport.

**Non-goals**
- Managing more than one Bose device simultaneously (keep "first connected").
- Firmware updates (fblock 3). Too risky to get wrong; explicitly excluded.
- BLE/GATT transport. RFCOMM only, but the transport is behind a protocol so
  BLE could be added later.
- The final visual design (separate round).
- Supporting macOS < 26.

**Anti-goals** (failure even if it "works")
- Any fixed `sleep` used to wait for device state. State changes must arrive
  as notifications or be awaited with a bounded, cancellable wait on a
  specific condition.
- Spinning a run loop in a polling loop.
- Feature logic that branches on product *name* substrings.
- Sending a command the device has not advertised support for.
- UI code that knows BMAP byte layouts.
- Opening the app causing a new Bluetooth audio connection that displaces
  another device (current behaviour to preserve).

## 3. Constraints

- macOS 26+ deployment target (required for `glassEffect`). Universal binary
  (arm64 + x86_64).
- Swift 6 language mode with strict concurrency checking on.
- IOBluetooth is callback/run-loop based and not `Sendable`; it must be
  confined to one thread.
- Ad-hoc signing with the stable designated requirement from `build.sh` must
  be preserved so the Bluetooth TCC grant survives rebuilds.
- Bundle ID stays `com.bosebuddy.app`; existing `UserDefaults` keys
  (`showBatteryInMenuBar`, `confirmBeforeSwitch`, `hasCompletedOnboarding`,
  `showUnnamedDevices`) are migrated or kept so users don't lose settings.
- CI currently runs on `macos-14`; it must move to a runner with the macOS 26
  SDK.
- Hardware is available only to the owner. Anything not covered by unit tests
  must be verifiable with the probe tool and a short manual checklist the owner
  runs.

## 4. Approaches considered

| | Approach | Trade-off |
|---|---|---|
| **A (chosen)** | Layered rebuild: protocol / transport / device-features / app, with runtime discovery and per-feature modules plus a data-only product profile. | Most up-front work; only option that is both stable and extensible. |
| B | Incremental refactor: replace transport, split controller into files. | Faster, lower risk, but features stay hard-wired into a central object; every new product touches core code. |
| C | Fully data-driven: declarative feature table + generic UI. | Maximally flexible on paper; poor fit for stateful features (peers, mode configs), loses type safety. |

The owner picked **A**.

## 5. Architecture

### 5.1 Package layout

Move from a `swiftc`-over-a-glob build to a SwiftPM package. `build.sh`
continues to produce the signed `.app` bundle (SwiftPM builds the executable;
the script assembles and signs the bundle).

```
Package.swift
Sources/
  BMAP/            pure protocol: no I/O, no Apple frameworks beyond Foundation
  BoseTransport/   RFCOMM link, framing, request/response correlation
  BoseKit/         device session, capability discovery, feature modules, product profiles
  BoseBuddyApp/    AppKit/SwiftUI: status item, popover, onboarding, settings, system integration
  bose-probe/      CLI: connect, discover, dump; raw get for exploration
Tests/
  BMAPTests/
  BoseTransportTests/
  BoseKitTests/
```

Dependency direction is strictly downward:
`BoseBuddyApp → BoseKit → BoseTransport → BMAP`, `bose-probe → BoseKit`.

### 5.2 BMAP (protocol)

- `BMAPOperator`, `FunctionAddress { fblock: UInt8, function: UInt8 }`,
  `BMAPPacket` (address, deviceID, port, operator, payload).
- `BMAPEncoder` / `BMAPFramer`: the framer is a *streaming* decoder that
  accepts arbitrary byte chunks and yields whole packets, retaining partial
  tails across calls. It enforces the 255-byte payload limit and has a
  documented recovery policy for garbage (drop to next plausible header; log).
- `BMAPError` / `DeviceErrorCode` as typed enums (replacing raw `UInt8` +
  string lookup).
- `ByteReader` / `ByteWriter`: bounds-checked cursor helpers so feature
  decoders never index raw arrays. Decoding failures throw
  `DecodeError(address, offset, reason)` instead of silently defaulting.
- MAC address as a value type `BluetoothAddress` (6 bytes, canonical
  formatting, parsing) instead of strings everywhere.

### 5.3 BoseTransport

- `protocol BMAPTransport: Sendable` with
  `send(_:) async throws -> [BMAPPacket]` semantics provided by the
  correlator, plus `notifications: AsyncStream<BMAPPacket>` and
  `state: AsyncStream<LinkState>`. A `FakeTransport` implementation lives in
  tests and drives everything above this layer.
- `RFCOMMChannelDriver`: owns IOBluetooth on a dedicated thread with its own
  run loop. **No polling.** It runs `CFRunLoopRun()` and reacts to delegate
  callbacks only. Writes are submitted via `CFRunLoopPerformBlock`. Incoming
  bytes are fed to the framer; whole packets are handed to the correlator.
- `RequestCorrelator` (an `actor`):
  - One outstanding request per `FunctionAddress` at a time; requests to
    different addresses may overlap if the device tolerates it (initially:
    serialize everything — conservative, measured later).
  - A request completes when a packet with the same address and a terminal
    operator arrives (`status`, `result`, `error`). `processing` extends the
    deadline. `start` operations complete on `result` or `error`.
  - Multi-packet responses (e.g. mode list) are handled by the feature
    declaring a completion predicate, not by a "drain for 300 ms" timer.
  - Each request has a per-call deadline implemented with structured
    concurrency (`withThrowingTaskGroup` + `Task.sleep` as the *timeout
    arm*, which is a deadline, not a state wait). Cancellation of the caller
    cancels the request.
  - Packets that match no pending request are published on
    `notifications`. This is how unsolicited battery/mode/peer changes reach
    the app.
- Channel discovery: try the RFCOMM channel advertised in the device's SDP
  record for the BMAP/SPP service first; fall back to the known channel list
  `[8, 2, 9]` only if SDP lookup fails. No name heuristics.
- Link loss is reported once as a state transition; the session above decides
  whether to reconnect.

### 5.4 BoseKit

**DeviceSession** (an `actor`): the single owner of one connected device.
Lifecycle: `connecting → discovering → ready → closed(reason)`.

1. Open transport.
2. **Discovery:** read product info (product ID, variant, firmware, serial,
   name) and the supported-function-block list, then per-block supported
   functions. Result: `CapabilitySet` (a set of `FunctionAddress`es plus
   product identity).
3. Instantiate every registered `Feature` whose `requirements` ⊆
   `CapabilitySet`.
4. Load each feature's initial state (in a bounded, ordered sequence so the
   first screen fills fast: battery and modes before the paired-device list).
5. Route notifications to the feature that owns the address.

**Feature** protocol — one type per feature, each in its own file:

```swift
protocol Feature: Sendable {
    associatedtype State: Sendable & Equatable
    static var id: FeatureID { get }
    static var requirements: Set<FunctionAddress> { get }
    static func makeIfSupported(_ caps: CapabilitySet, profile: ProductProfile) -> Self?
    func load(using: FeatureContext) async throws -> State
    func apply(notification: BMAPPacket, to state: State) -> State?
}
```

Commands are typed methods on each feature (e.g.
`NoiseModes.select(_ mode: ModeID)`), which send through the context and
return when the device confirms via the correlator — not after a sleep.
Where the device confirms only by a later notification (e.g. peer connect),
the command awaits that notification with a deadline.

Initial features (each gated by discovery):
`ProductInfo`, `Battery`, `NoiseModes` (fblock 31 modes + current mode;
read-only mode configs at first), `Equalizer`, `Sidetone`, `Multipoint`,
`PairedDevices` (list, info, connect, disconnect, remove), `AudioSource`,
`PairingMode`, `Power`. Further features are added from the probe results
(§7).

**ProductProfile**: a data table keyed by product ID (+ variant) holding
only things discovery cannot tell us: display name fallback, preferred
RFCOMM channel order, EQ band labels, default mode names, known quirks as
named flags (e.g. `.sidetoneRequiresEnableByte`). Unknown products get a
generic profile and still work through discovery.

**Policies** are separate from features. `PeerSwitchPolicy` encodes the
"two audio slots full → drop the non-Mac device / ask the user" rule as a
pure function over the peer list, unit-tested.

**State exposure:** `DeviceSession` publishes an immutable `DeviceSnapshot`
(product identity + per-feature states) via `AsyncStream`. The app layer
never calls into features directly except through a narrow `DeviceCommands`
interface.

### 5.5 System integration (in BoseBuddyApp or a small `BoseSystem` target)

- `PairedHeadphonesLocator`: lists paired devices and identifies Bose devices
  by **Bluetooth vendor ID / SDP service** rather than name, falling back to
  name only if vendor ID is unavailable. Runs off the main thread (TCC prompt
  can block).
- `AudioRouteObserver`: CoreAudio property listener only. The 2-second
  watchdog timer and the `beginActivity` App Nap opt-out are removed.
  Matching a CoreAudio device to the headphones uses the Bluetooth address
  in the device UID where available, not the name.
- `IOBluetoothDevice` connect/disconnect notifications
  (`register(forConnectNotifications:)`) drive auto-attach instead of
  polling when the popover opens.
- `LoginItem`, `Preferences` (typed wrapper over `UserDefaults` with the
  existing keys).

### 5.6 BoseBuddyApp

- `AppModel` (`@Observable`, `@MainActor`): subscribes to the session's
  snapshot stream and exposes view state; forwards user intents to
  `DeviceCommands`. Holds per-action progress as a typed enum
  (`PendingAction.mode`, `.eq(band:)`, `.peer(BluetoothAddress)`), not strings.
- Views split by feature (`BatteryView`, `ModesView`, `EQView`,
  `DevicesView`, `SettingsMenu`, `OnboardingView`). Each view is shown only
  if its feature exists in the snapshot.
- Liquid Glass: adopt `glassEffect` / `GlassEffectContainer` for the panel
  and controls as a baseline; the full visual redesign is a later round.
- Errors surface as typed, user-facing messages mapped in one place.
- Demo/snapshot modes: replaced by a `PreviewSession` built on
  `FakeTransport` with scripted device replies, used by SwiftUI previews and
  the snapshot command. Test and debug harnesses (`--selftest`,
  `--switch-test`, `--login-test`, `--render`) leave the app binary;
  their useful parts move into `bose-probe` and unit tests.

## 6. Logging and diagnostics

- `os.Logger` with subsystem `com.bosebuddy.app` and categories
  `transport`, `session`, `feature.<id>`, `ui`. Packet hex dumps at `.debug`.
- Keep `~/Library/Logs/BoseBuddy.log` as a user-shareable file (the README
  tells users to attach it), written via a small rotating file sink, size
  capped.
- Settings menu item "Copy diagnostics" produces product ID, firmware,
  capability set and the last N log lines.

## 7. Discovering "all features" on the QC Headphones

The full BMAP function catalogue for `0x4075` is not documented. The plan
is evidence-driven:

1. Build `bose-probe` early (right after BMAP + transport).
2. Owner runs `bose-probe dump` with the headphones connected; it records
   the supported fblocks/functions and the `get` response for each readable
   function into a JSON file committed under `docs/devices/0x4075.json`.
3. Each advertised function is mapped to a known feature (from existing code
   and public reverse-engineering notes) or listed as unknown.
4. Features beyond parity are prioritized with the owner from that list.
   Candidates if advertised: auto-off timer, voice prompts / language,
   wear detection / auto-pause, button/shortcut configuration, custom mode
   editing (CNC level, wind block per mode), remove paired device, device
   rename.

If the device does not support function-level discovery, the probe falls
back to issuing `get` on each address in known ranges and recording which
return `unsupported` versus data; this is read-only and safe.

## 8. Testing and verification

- **BMAP:** encode/decode round trips, framer with chunk splits at every
  byte boundary, malformed input, ByteReader bounds.
- **Transport:** correlator against a fake channel: in-order, interleaved
  notifications, `processing` extension, timeouts, cancellation, link loss
  mid-request.
- **BoseKit:** each feature decodes captured payloads (from the probe dump
  and existing known layouts); session discovery + feature instantiation
  against scripted fake devices (full-featured, minimal, unknown product);
  `PeerSwitchPolicy` table tests.
- **App:** `AppModel` driven by `PreviewSession`; no hardware.
- **Hardware:** a written manual checklist in `docs/` that the owner runs on
  the QC Headphones before release (connect, every control, peer switch,
  link loss and recovery, sleep/wake).
- CI: `swift build`, `swift test`, then `make build` on a macOS 26 runner.

## 9. Migration

Rebuild on a branch. Old `Sources/` is replaced, not kept alongside.
Preferences keys preserved. `Makefile` targets (`build`, `run`, `install`,
`package`, `clean`) keep working; `selftest` is replaced by `make test`
(unit tests) and `make probe`. README, INSTALL and CHANGELOG updated;
minimum macOS changes to 26.

## 10. Decisions from review

These came out of the builder check. Items marked *(designer's call)* were
decided by the designer and can be overridden by the owner.

**10.1 When the device doesn't notify** *(designer's call)*. Each feature
declares a `RefreshPolicy`: `.notified` (state arrives as notifications),
`.periodic(interval)` (a slow timer read while someone is watching: the
popover is open, or the menu bar battery is shown; battery defaults to 60 s),
or `.onDemand` (read when the popover opens). A command is confirmed by one
of three things, declared per command: the correlator reply, an awaited
notification, or a **bounded read-back**. A read-back re-reads that one
function with backoff (e.g. 200 ms, 400 ms, 800 ms…) until the condition
holds or the deadline passes. That counts as waiting on a condition, so it
does not break the "no fixed sleeps" anti-goal. Commands the device does not
answer (e.g. DISCONNECT 4.2) are sent fire-and-forget and confirmed by
read-back. The probe results decide which policy each feature gets on the QC
Headphones. Until then, features use the polling that today's code relies on.

**10.2 Capabilities without function-level discovery** *(designer's call)*.
`ProductProfile` may carry a **seed capability set** for known products.
`0x4075` is seeded from the functions today's code already uses
successfully. Discovery, when available, overrides the seed. Unknown
products that offer no discovery get a read-only `get` sweep over known
feature addresses at connect time. Anything that answers with data counts as
supported. Write commands are only ever sent to addresses in the resulting
capability set.

**10.3 Attach, Mac audio and reconnect** *(designer's call, preserving
today's behaviour)*. BoseBuddy never starts a Mac audio connection (CONNECT
4.1 to the local MAC) unless the user explicitly asks. The control link
attaches automatically only when IOBluetooth reports the headphones
connected to the Mac, or when a matching CoreAudio output exists. After a
link loss there is **no retry loop**. The session goes to `closed` and
re-attaches when IOBluetooth next reports a connection, on system wake if
the headphones are connected, or when the user clicks Connect.

**10.4 Sequencing** *(owner's decision)*. This rebuild ends at **feature
parity** with today's app, plus the probe tool. BoseKit features are built
against the byte layouts the current code already uses. `bose-probe` is
built right after BMAP and the transport. The owner runs it on the QC
Headphones partway through, and the dump is committed to
`docs/devices/0x4075.json`. It is used to check the parity features and to
set their refresh policies (§10.1). Features beyond parity (§7 step 4) go in
a **separate follow-up plan** based on that dump. The full Liquid Glass
visual redesign is also a separate round. This rebuild only applies
`glassEffect` as a baseline.

## 11. Left to the builder

- Exact file split within each module, naming of internal types.
- Whether the correlator allows concurrent requests to different addresses
  (start serialized; relax only with evidence).
- Log rotation size and diagnostics line count.
- Order of feature loading after discovery, as long as battery and modes
  come first.
- Implementation of the SDP channel lookup.
