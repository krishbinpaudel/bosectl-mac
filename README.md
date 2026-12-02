<p align="center">
  <img src="docs/icon.png" width="128" alt="bosectl icon">
</p>

<h1 align="center">bosectl</h1>

<p align="center">
  <strong>Control your Bose headphones from the macOS menu bar.</strong><br>
  No phone app, no account, no cloud.
</p>

<p align="center">
  <a href="https://github.com/krishbinpaudel/bosectl-mac/releases/latest"><strong>Download</strong></a> ·
  <a href="https://krishbinpaudel.github.io/bosectl-mac/">Website</a> ·
  <a href="#supported-headphones">Supported headphones</a> ·
  <a href="#credits">Credits</a>
</p>

<p align="center">
  <img src="docs/popover.png" width="340" alt="bosectl menu bar panel">
</p>

bosectl is a fork of [**BoseBuddy**](https://github.com/anmolsdua/BoseBuddy),
rebuilt for stability and for more headphones. It talks to the headphones over
the Mac's existing Bluetooth connection and puts noise control, connected
devices, battery, EQ and more in the menu bar.

> **Independent project.** bosectl is not made, endorsed, sponsored or
> supported by Bose Corporation, and has no connection to it. No Bose
> software, firmware or artwork is included. See [Disclaimer](#disclaimer).

## What's new compared with BoseBuddy

bosectl 2.0 started from BoseBuddy 1.1.4. Everything you rely on still
works: opening the app never starts an audio connection, and switching drops
the non-Mac device by default. BoseBuddy settings carry over the first time
bosectl runs.

**For you**

- **Menu bar at a glance.** The model's short name (`QC2`) with a battery
  bar underneath. The headphones icon appears only for models bosectl
  doesn't know by name. The bar is coloured only
  when it matters: red when low, green while charging.
- **More controls.** Noise cancelling on/off and strength (0–10), Immersive
  Audio (Off / Still / Motion), the Shortcut button action, and classic
  noise cancelling (Off / Low / High) on QC35-generation headphones.
- **Keyboard shortcut for noise modes.** Press **⌃⌥N** in any app to switch
  to the next mode; a small label shows which. Change it or turn it off from
  the gear menu (**Noise Mode Shortcut…**). On QC35-generation headphones it
  steps noise cancelling Off → Low → High.
- **Updates in one click.** Gear menu > **Check for Updates…**. If there's a
  newer release, **Install & Relaunch** downloads it, checks it against the
  release's checksums and code signature, and swaps it in. Settings and
  permissions carry over. bosectl never checks on its own.
- **Low battery notifications**, like AirPods: at 20% and again at 10%,
  once each until the headphones are charged. Turn them off in the gear menu.
- **Auto-Off** from the gear menu: Never, 5, 20 or 40 minutes, 1 or 3 hours,
  the same choices as the Bose app.
- **Rename your headphones** from the gear menu or by double-clicking the name.
- **Several Bose headphones?** Switch between them from the header.
- **Spotlight, Siri and Shortcuts.** Type "ANC off", "aware", "spatial",
  "battery" or "multipoint" in Spotlight, or say "bosectl ANC off". Actions
  use your headphones' own mode names and paired devices.
- **A Control Center-style panel** on Liquid Glass. It opens without taking
  focus from the app you're in, and the first click always works.
- **Live updates.** Changes made on the headphones show up while the panel is open.
- **Tidier device list.** Disconnected devices are hidden behind
  "Show N Disconnected", and Multipoint is a switch next to the Devices heading.

**Under the hood**

- **Works with more headphones.** Instead of hard-coding one model, bosectl
  asks the headphones which features they have (BMAP block listing) and only
  shows those. See [Supported headphones](#supported-headphones).
- **Rebuilt as layered Swift modules**: protocol, transport, device features,
  macOS integration and UI. Dependencies only point downward, and each
  module has its own tests (338 unit tests, no hardware needed).
- **Event-driven Bluetooth.** A dedicated thread sleeps until Bluetooth has
  data. No busy-wait loop, no polling watchdog, no fixed sleeps. Every
  command is confirmed by the headphones' reply.
- **Light on the battery.** With the panel closed, the only thing bosectl
  reads is the battery, every five minutes.
- **Crash fixes** for macOS 26 delivering Bluetooth callbacks on background queues.
- **`bose-probe`**: a read-only CLI that records everything a pair of
  headphones answers, so new models can be added from evidence.

The full list is in [CHANGELOG.md](CHANGELOG.md).

## Supported headphones

| Headphones | Status | What works |
|---|---|---|
| **QuietComfort Headphones (2023)** · `0x4075` | ✅ Verified | Modes, noise control, EQ, sidetone, devices and multipoint, battery and charging, rename, power off |
| **QC 2 / QC Ultra-generation headphones** · `0x4083` | ✅ Verified | Everything above, plus noise-cancelling strength, Immersive Audio, the Shortcut button and Auto-Off |
| **QC Ultra Earbuds, QC Earbuds II** and other models with noise-control modes | 🟡 Expected | Each feature the headphones report. The mode layout is detected automatically |
| **QC35 / QC35 II** | 🟡 Expected | Battery, name, devices, multipoint, power, noise cancelling Off / Low / High |
| **NC700** and others whose only noise control is the older level setting | 🟠 Partial | Everything except noise cancelling (that setting's write format is unknown) |

**Verified** means tested on real hardware. **Expected** means the model uses
the same protocol and bosectl detects what it supports, but nobody has tested
it yet. If you have one, a short report helps a lot. Run:

```sh
make probe      # quit bosectl first; writes docs/devices/probe-<time>.json
```

and attach the file to an issue. Adding a model is data, not code; see
[docs/adding-a-product.md](docs/adding-a-product.md).

## Install

Requires **macOS 26 on Apple silicon**.

1. Download **`bosectl-mac-2.4.0.dmg`** from
   [Releases](https://github.com/krishbinpaudel/bosectl-mac/releases/latest).
2. Drag **bosectl** to **Applications**.
3. The first launch is blocked by Gatekeeper because the app isn't
   notarized. Right-click it and choose **Open**, or go to **System Settings →
   Privacy & Security → Open Anyway**. Or run:

   ```sh
   xattr -dr com.apple.quarantine /Applications/bosectl.app
   ```

   Don't click **Move to Trash**. Full walkthrough: [INSTALL.md](INSTALL.md).
4. Allow **Bluetooth** access when asked.
5. Connect the headphones to this Mac as usual. bosectl attaches on its own.

Moving from BoseBuddy? Quit BoseBuddy first; the headphones allow one control
connection at a time. Your settings come across automatically.

## Using it

- **Click the menu bar icon** to open the panel. Click a device to connect or
  disconnect it. When both audio connections are in use, bosectl drops the
  non-Mac device, or asks you which one if you turn that on in the gear menu.
- **Gear menu**: rename the headphones, the battery in the menu bar, launch
  at login, the noise mode shortcut, low battery notifications, the Hammerspoon helper, a diagnostic report, checking for updates, show or hide disconnected and unnamed devices, power off, the
  setup guide.
- **Spotlight / Siri / Shortcuts**: search "ANC", "aware", "spatial",
  "battery", "connect" or "multipoint".

### Show the icon only while headphones are connected

With [Hammerspoon](https://www.hammerspoon.org), bosectl can run only while
your Bose headphones are connected to this Mac, so its icon appears and
disappears with them:

With Hammerspoon installed, choose **Show Only While Connected
(Hammerspoon)** from the gear menu. bosectl ships the helper script: it
copies it into Hammerspoon's config folder, adds
`require("bosectl").start()` to `init.lua` unless it's already there, and
restarts Hammerspoon. Nothing else in your config changes. Once set up, the
item shows a checkmark; after an update that changes the script, it reads
**Update Hammerspoon Helper**. To set it up by hand instead:

```sh
cp extras/hammerspoon/bosectl.lua ~/.hammerspoon/
echo 'require("bosectl").start()' >> ~/.hammerspoon/init.lua
```

and choose **Reload Config** from the Hammerspoon menu. There's nothing to
configure. bosectl lists the Bose headphones paired with this Mac in
`~/Library/Application Support/bosectl/headphones.json`, and the script
recognises any of them by address, so renaming them doesn't matter. It
reacts when macOS adds or removes an audio device; it doesn't poll. Run
bosectl once first so the list exists. While bosectl isn't running you
can't use it to connect the headphones; connect them from Bluetooth settings
and bosectl starts on its own.

### Reporting a problem

No terminal needed:

1. Connect the headphones to the Mac and try whatever doesn't work, so it's
   in the log.
2. Open the panel, click the gear and choose **Save Diagnostic Report…**.
   It takes up to a minute while bosectl reads the headphones. Audio keeps
   playing, but the controls pause until it's done.
3. A file named `bosectl-report-<date>.zip` appears on your Desktop. Send it
   with a sentence about what went wrong.

The report is read-only: it never changes a setting on the headphones. It
holds the connection log, every packet exchanged with the headphones,
everything they answer to a read, your macOS version and Mac model, and any
bosectl crash reports. It also contains the names of your headphones and of
the phones and computers paired with them, so only send it to someone you
trust. Nothing is sent anywhere by bosectl itself.

## Build from source

Requires macOS 26 and Xcode 26 (Swift 6.2).

```sh
git clone https://github.com/krishbinpaudel/bosectl-mac.git
cd bosectl-mac
make test       # unit tests, no hardware needed
make build      # dist/bosectl.app (Apple silicon, ad-hoc signed)
make install    # copy to /Applications and launch
make package    # dist/release: dmg, zip, source zip, SHA256SUMS
```

`swift run bosectl --snapshot out.png` renders the panel against simulated
headphones.

### Architecture

```
bosectl (app shell) ─▶ BosectlCore ─▶ BoseKit ─▶ BoseTransport ─▶ BMAP
                            └───────▶ BoseSystem ─┘
bose-probe (CLI) ─▶ BoseKit, BoseSystem
```

| Module | Responsibility |
|---|---|
| `BMAP` | Packets, streaming framer, bounds-checked readers. No I/O. |
| `BoseTransport` | RFCOMM on a dedicated Bluetooth thread; matches replies to requests; publishes unsolicited status as notifications. |
| `BoseKit` | Device session, capability discovery, one module per feature, product profiles as data. |
| `BoseSystem` | Finding paired headphones, CoreAudio routes, preferences, logging. |
| `BosectlCore` | App model, connection coordinator, SwiftUI views. |

To add a feature, write one `Feature` type in `Sources/BoseKit/Features/` and
register it. The session only creates it when the headphones support it.

## Privacy

No accounts, analytics or cloud. Everything stays between the Mac and the
headphones. bosectl goes online only when you choose **Check for Updates…**:
it asks GitHub for the latest release and, if you install it, downloads it
from there.

## Credits

bosectl exists because of other people's work:

- **[BoseBuddy](https://github.com/anmolsdua/BoseBuddy)** by
  [anmolsdua](https://github.com/anmolsdua), the app this is forked from (MIT).
  The idea, the original menu bar app, multipoint management, the setup guide
  and much of the user-facing copy come from BoseBuddy.
- **[aaronsb/bosectl](https://github.com/aaronsb/bosectl)**: BMAP reverse
  engineering for QC Ultra and QuietComfort. A separate project; this app
  shares the name's idea but not its code.
- **[MadEyez/quietrebellion](https://github.com/MadEyez/quietrebellion)**:
  Android and Windows ports.
- **[based-connect](https://github.com/Denton-L/based-connect)**: the QC35
  noise-cancelling format.
- **[Gadgetbridge](https://gadgetbridge.org/gadgets/headphones/bose/)**:
  multipoint management reference.

## Disclaimer

bosectl is an independent, community-made project. It is **not affiliated
with, endorsed by, sponsored by or connected to Bose Corporation**. Bose,
QuietComfort and related product names are trademarks of Bose Corporation.
They are used here only to say which headphones the app works with. bosectl
contains no Bose software, firmware, logos or artwork. Its protocol support
comes from independent, publicly documented reverse engineering. Use it at
your own risk.

## License

MIT, like BoseBuddy. See [LICENSE](LICENSE). The original BoseBuddy copyright
notice is kept, as the license requires.
