# Installing bosectl (unsigned build)

**Requires macOS 26 or later.** BoseBuddy 1.1.x, the app bosectl is forked from, supports macOS 14–15.

bosectl is **ad-hoc signed, not notarized**. There is no Apple Developer ID
behind this build, so macOS Gatekeeper will block the first launch. That is
expected — it is not a damaged download.

Follow this once. After the app has been opened once, macOS remembers it and
later launches are normal.

## 1. Put bosectl in Applications

1. Download **`bosectl-mac-2.3.0.dmg`** from the [Releases](https://github.com/krishbinpaudel/bosectl-mac/releases/latest) page.
2. Open the DMG.
3. Drag **bosectl** into the **Applications** folder.
4. Eject the DMG.

Do not run it from the DMG or from Downloads. Running from Applications avoids
macOS's temporary "app translocation" path.

## 2. Open it once past Gatekeeper

### Option A — right-click Open (recommended)

1. Open **Applications** in Finder.
2. **Right-click** (or Control-click) **bosectl**.
3. Choose **Open**.
4. In the dialog, click **Open**.

### Option B — System Settings

Use this if double-clicking only offers **Done** / **Move to Trash**.

1. Double-click **bosectl**. When macOS says it can't verify the app, click
   **Done**. **Do not click “Move to Trash”.**
2. Open  → **System Settings** → **Privacy & Security**.
3. Scroll down to **Security**.
4. Next to “bosectl was blocked to protect your Mac”, click **Open Anyway**.
5. Authenticate with Touch ID or your password.
6. Click **Open** in the final dialog.

### Option C — Terminal

```sh
xattr -dr com.apple.quarantine /Applications/bosectl.app
open /Applications/bosectl.app
```

### What the dialogs mean

| Dialog | What to do |
|---|---|
| “Apple could not verify bosectl is free of malware…” | Click **Done**, then use Option A or B. |
| “bosectl cannot be opened because the developer cannot be verified.” | **Done** → System Settings → Privacy & Security → **Open Anyway**. |
| “bosectl is damaged and should be moved to the Trash.” | **Do not move it to Trash.** Run the Terminal command in Option C. |
| “bosectl was blocked to protect your Mac.” | System Settings → Privacy & Security → **Open Anyway**. |

## 3. Allow Bluetooth

macOS asks for Bluetooth access the first time bosectl connects:

1. Click **Allow**.
2. If you missed it: **System Settings → Privacy & Security → Bluetooth**, and
   switch **bosectl** on.

This is the normal macOS privacy prompt, not a Bose login.

## 4. Connect the headphones to this Mac

bosectl uses the Mac's Bluetooth connection and its existing pairing. There
is no separate pairing step to repeat after a restart.

1. Press the **Bluetooth button** on the headphones to switch the connection to
   this Mac.
2. Or open the **Bose app** on your iPhone, iPad, or Android device and select
   this Mac.
3. Open bosectl. It attaches automatically; if not, click **Connect**.

The Mac must be one of the headphones' two audio connections for bosectl to
control them. The other slot can be your phone or tablet.

## 5. Finish

Click the **headphones icon** in the menu bar. The header shows:

```
Connected to: Mac + iPhone
```

Use **Connect audio** on *This Mac* to bring up the Mac's audio without
dropping the other device.

## Why isn't it notarized?

Notarization requires a paid Apple Developer ID and an Apple review of every
build. bosectl is a local, open-source utility, so the release is ad-hoc
signed instead. The full source is in this repository; you can build it
yourself with `make package`.

The app has no accounts, telemetry, or cloud. It talks to the headphones over
Bluetooth and writes capped local logs in `~/Library/Logs`. It goes online
only when you choose **Check for Updates…**, to ask GitHub for the latest
release.

## Updating

Gear menu → **Check for Updates…**. If a newer version exists, click
**Install & Relaunch**: bosectl downloads it from GitHub, verifies it, replaces
itself and restarts. No Gatekeeper prompt this time, and your settings and
Bluetooth permission are kept. (Updating by downloading the dmg and replacing
the app still works too.)

## If it still won't open

- Confirm the app is in **/Applications**, not in the DMG or Downloads.
- Run the Terminal command from Option C.
- Check **System Settings → Privacy & Security** for a blocked-app message.
- Re-download the DMG.
- Build from source:
  ```sh
  make package
  open dist/bosectl.app
  ```

## If bosectl can't connect

- Press the headphones' **Bluetooth button** to switch the connection to this
  Mac, or use the **Bose app** on your phone/tablet.
- If both audio slots are taken, disconnect one.
- Check **System Settings → Privacy & Security → Bluetooth** for bosectl.
- Diagnostics: `~/Library/Logs/bosectl.log`.
