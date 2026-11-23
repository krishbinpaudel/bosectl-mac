# bosectl 2.0.0

The first release of **bosectl**: a fork of
[BoseBuddy](https://github.com/anmolsdua/BoseBuddy) 1.1.4, rebuilt for
stability and more headphones. **macOS 26 on Apple silicon.**

## Highlights

- **Menu bar at a glance**: the headphones icon, the model (`QC2`) beside it,
  and a battery bar beneath that's coloured only when low or charging.
- **More controls**: noise-cancelling strength, Immersive Audio, the Shortcut
  button, QC35-style Off / Low / High noise cancelling.
- **Rename headphones**, and switch between several Bose headphones.
- **Spotlight, Siri and Shortcuts**: "ANC off", "aware", "battery", "connect iPhone".
- **A Control Center-style Liquid Glass panel** that doesn't steal focus.
- **More headphones**: features are discovered from the headphones
  themselves. See [Supported headphones](https://github.com/krishbinpaudel/bosectl-mac#supported-headphones).
- **Rebuilt internals**: event-driven Bluetooth, no polling, 270 unit tests.

Moving from BoseBuddy: quit it first. Your settings come across automatically.

## Install

bosectl is **not notarized**, so Gatekeeper blocks the first launch.

1. Download `bosectl-mac-2.0.0.dmg` and drag **bosectl** to **Applications**.
2. Right-click **bosectl → Open → Open**, or **System Settings → Privacy &
   Security → Open Anyway**, or run
   `xattr -dr com.apple.quarantine /Applications/bosectl.app`.
3. Allow Bluetooth when asked.

Check the download against `SHA256SUMS.txt`.

---

bosectl is an independent project, not affiliated with, endorsed by or
connected to Bose Corporation. Bose and QuietComfort are trademarks of Bose
Corporation, used only to identify compatible headphones.
