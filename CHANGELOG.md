# Changelog

## 2.4.0 — 2026-12-02

- **Check for Updates…** in the gear menu. When GitHub has a newer release,
  **Install & Relaunch** downloads its zip, verifies it against the
  release's SHA256SUMS.txt, the bundle ID, the version and the code
  signature, replaces the app (putting the old one back if anything fails)
  and relaunches. bosectl only goes online when you choose this.
- **Noise mode shortcut**: **⌃⌥N** switches to the next noise mode from
  any app, with a brief on-screen label naming it. Gear menu > Noise Mode
  Shortcut… to record a different one or turn it off. If another app
  already uses the combination, bosectl says so. Works without
  Accessibility permission. QC35-generation headphones step noise
  cancelling Off → Low → High.
- **Low battery notifications**, like AirPods: a notification at 20% and
  again at 10%, once each per discharge. A level that wobbles around a
  threshold doesn't repeat it, and neither does reconnecting or relaunching;
  they come back after the headphones charge. Nothing is sent while
  charging. Gear menu > Low Battery Notifications (on by default). macOS
  asks for permission the first time.

## 2.3.0 — 2026-12-02

- **Save Diagnostic Report…** in the gear menu, for testers who don't use
  the terminal. It saves a zip on the Desktop with a summary (Mac, macOS,
  paired headphones, session state), a read-only scan of everything the
  headphones answer (the `bose-probe dump` format), the logs, this run's
  detailed log and recent crash reports, then shows it in Finder.
- **Protocol log**: every packet to and from the headphones is written to
  `~/Library/Logs/bosectl-protocol.log` (1 MB, plus one older file), and
  session progress (what was discovered, which features loaded) to
  `bosectl.log`.
- `bose-probe dump` shares the app's scan, and now reads the headphones'
  name correctly.

## 2.2.0 — 2026-12-01

- **One-click Hammerspoon setup**: the app now ships the helper. Gear menu >
  **Show Only While Connected (Hammerspoon)** copies it into Hammerspoon's
  config folder, adds `require("bosectl").start()` to `init.lua` unless it's
  already there, and restarts Hammerspoon. A checkmark shows when it's set
  up; **Update Hammerspoon Helper** appears when a newer script ships. The
  item is hidden when Hammerspoon isn't installed.

## 2.1.0 — 2026-11-30

- **Auto-Off** in the gear menu: Never, 5, 20 or 40 minutes, 1 or 3 hours
  (Bose QC 2 / 0x4083). The format was worked out against the Bose app.
- **Calmer menu bar**: the item keeps one shape from launch to connected:
  the model name shows dimmed straight away, the battery bar keeps its
  space while the level loads, and changes cross-fade. The name is smaller
  and the bar thinner, so it takes less room.
- **No redundant commands**: picking the mode or setting the headphones
  already have sends nothing.
- **Show the icon only while connected** with the optional Hammerspoon
  helper in `extras/hammerspoon`. bosectl lists your paired Bose headphones
  in `~/Library/Application Support/bosectl/headphones.json`, and the helper
  starts and quits bosectl as they connect and disconnect.

## 2.0.0 — 2026-11-22 · bosectl

The first release of **bosectl**, a fork of BoseBuddy 1.1.4 (entries below
2.0.0 are BoseBuddy's history). A ground-up rebuild for stability and more
headphones. Behaviour you rely on is unchanged: opening the app never starts an
audio connection, switching drops the non-Mac device by default, and
BoseBuddy's settings are imported on first launch.

- **Renamed to bosectl**, with a new, original app icon. Not affiliated with Bose.
- **Menu bar**: the model's short name (headphones icon for unknown
  models) with a battery bar beneath, coloured only when low (red) or charging (green).
- **Rename headphones** from the gear menu or by double-clicking the name.
- **Several Bose headphones**: choose which one to control from the header.
- **Broader product support**: features come from the headphones' own block
  listing; the mode-record layout is detected; QC35-generation noise
  cancelling (Off / Low / High).
- **Panel no longer steals focus**; the first click in it always works.
- **Multipoint switch** beside the Devices heading; disconnected devices
  are hidden behind "Show N Disconnected".
- Spotlight finds actions without typing the app name first ("ANC off").

**Requires macOS 26 on Apple silicon.**

- **More controls** (Bose QC 2 / 0x4083, mapped with `bose-probe diff`):
  noise cancelling on/off and strength, Immersive Audio (Off / Still /
  Motion), and the Shortcut button action.
- **Live panel**: settings changed on the headphones appear while it's open.
- **Light on the headphones**: refresh timers exist only while needed; with
  the panel closed only the battery is read, every five minutes.
- **Control Center-style panel** and an SF Symbol menu bar item.
- **Spotlight, Siri and Shortcuts actions.** Type or say “Set Bose ANC off”,
  “Set Bose to Aware”, “Connect iPhone to Bose” or “Bose battery”. Actions
  resolve against the headphones' own modes and paired devices.

- **Layered Swift package.** Protocol, transport, device features, system
  integration and UI are separate modules with one-way dependencies and their
  own tests (140+ unit tests; no hardware needed).
- **Event-driven Bluetooth.** The RFCOMM channel lives on a dedicated thread
  that sleeps until Bluetooth has something to say. The 8 ms busy-wait loop is
  gone.
- **Replies are matched to requests.** Status updates the headphones send on
  their own (battery, mode, devices) now reach the app instead of being
  dropped or mistaken for a reply.
- **No fixed sleeps.** Commands are confirmed by the device's reply, a
  notification, or a bounded read-back, not "sleep and hope".
- **No polling watchdog.** The 2-second CoreAudio timer and the App Nap opt-out
  are removed; macOS audio and Bluetooth connect/disconnect events drive
  everything. Periodic reads (battery, devices) happen only while the panel
  is open or the menu bar shows the battery.
- **Capability discovery.** Features appear only when the headphones support
  them; adding a feature or a product is a local change.
- **Products recognised by Bluetooth Device ID** (Bose vendor ID) instead of
  name matching.
- **No reconnect loop.** After the link drops BoseBuddy waits for macOS to
  report the headphones again, the Mac to wake, or a click on Connect.
- **Liquid Glass** baseline for the panel and setup guide.
- **`bose-probe`**: a read-only tool that records every function the connected
  headphones answer, for adding features and products from evidence.
- Removed the debug launch flags (`--selftest`, `--switch-test`, `--render`,
  …); use `make test`, `make probe` and `--snapshot`.

## 1.1.4 — 2026-11-08

- Hide unnamed MAC-only entries in the paired-device list by default. These
  are stale entries in the headphones' memory that the Bose app suppresses.
- Add **Show unnamed devices** to the gear menu for anyone who wants the full
  list.
- Switching still defaults to disconnecting the non-Mac device.

## 1.1.3 — 2026-11-08

- Switching now defaults to disconnecting the **non-Mac** device, so the Mac
  keeps its connection without a prompt.
- The device chooser is opt-in: turn on **Ask which device to disconnect** in
  the gear menu to pick which device to drop.

## 1.1.2 — 2026-11-08

- BoseBuddy now recognizes a Mac that macOS already shows connected, even when
  the IOBluetooth paired-device entry reports `connected=false`, and attaches
  over the existing link.
- Connection directions now point to the headphones' **Bluetooth button** or
  the **Bose app** on iPhone/iPad/Android, not System Settings.

## 1.1.1 — 2026-11-08

- Opening BoseBuddy no longer initiates a Bluetooth connection. It attaches
  only when the Mac is already connected, so opening the menu cannot displace
  the iPhone/iPad connection.
- If the Mac is not connected, **Connect** now asks you to connect the
  headphones in System Settings → Bluetooth first.

## 1.1.0 — 2026-11-08

- Simplified the connection to use the Mac's existing Bluetooth pairing;
  removed the separate pairing step that had to be repeated after headphone
  restarts.
- The Mac must be connected to the headphones; BoseBuddy manages the other
  multipoint device and can bring the Mac's audio online.
- Reworked the setup guide to connect the headphones to macOS.
- The header shows `Control`; the Mac row shows `Control` or
  `Control + Audio`.
- Removed the alternate control transport, its probe, and the retry-pairing UI.

## 1.0.0 — 2026-11-08

First public release.

- A separate control path that did not use one of the headphones' two audio
  slots.
- Paired-device list with green connected indicators, active-audio marker, and
  Connect / Disconnect / Switch actions.
- Switch chooser: when both audio slots are in use, choose which device to
  disconnect. On by default; when off, the non-Mac device is dropped.
- Mac audio on demand via `CONNECT [4.1]` for this Mac, without disturbing the
  other connection.
- Battery, charging, noise-control modes, multipoint, 3-band EQ, sidetone.
- First-run setup guide: permissions, pairing, and connection.
- Universal binary (Apple Silicon + Intel), macOS 14+.
- Stable designated requirement so the Bluetooth permission grant survives
  rebuilds.
- Local diagnostics log at `~/Library/Logs/BoseBuddy.log`.
