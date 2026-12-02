# bosectl 2.2.0

**macOS 26 on Apple silicon.** Upgrading: replace the app in Applications;
settings are kept.

## What's new

- **One-click Hammerspoon setup.** bosectl now ships its
  [Hammerspoon](https://www.hammerspoon.org) helper, which shows the menu bar
  icon only while your headphones are connected. Choose **Show Only While
  Connected (Hammerspoon)** from the gear menu: bosectl copies the helper into
  Hammerspoon's config folder, adds `require("bosectl").start()` to
  `init.lua` unless it's already there, and restarts Hammerspoon. Nothing
  else in your config changes. A checkmark shows once it's set up, and
  **Update Hammerspoon Helper** appears when a newer helper ships. The item
  is hidden if Hammerspoon isn't installed.

## Install

Download `bosectl-mac-2.2.0.dmg`, drag bosectl to Applications. The app isn't
notarized: right-click it and choose **Open** the first time, or see
[INSTALL.md](https://github.com/krishbinpaudel/bosectl-mac/blob/main/INSTALL.md).

bosectl is an independent project, not affiliated with or endorsed by Bose Corporation.
