# bosectl 2.3.0

**macOS 26 on Apple silicon.** Upgrading: replace the app in Applications;
settings are kept.

## What's new

- **Save Diagnostic Report…** in the gear menu. If something doesn't work
  with your headphones, connect them, try it, then choose this. After about a
  minute a `bosectl-report-<date>.zip` appears on your Desktop; send it along
  with a sentence about what went wrong. No terminal needed.

  The report only reads from the headphones; it never changes a setting. It
  contains bosectl's logs, the messages exchanged with the headphones,
  everything they answer to a read, your macOS version and Mac model, and
  any bosectl crash reports. It also includes the names of your headphones
  and of the devices paired with them, so only send it to someone you trust.
  bosectl itself never sends anything anywhere.
- **More detailed logs** in `~/Library/Logs`, kept to a small size.

Especially wanted: reports from **QC35 / QC35 II** owners.

## Install

Download `bosectl-mac-2.3.0.dmg`, drag bosectl to Applications. The app isn't
notarized: right-click it and choose **Open** the first time, or see
[INSTALL.md](https://github.com/krishbinpaudel/bosectl-mac/blob/main/INSTALL.md).

bosectl is an independent project, not affiliated with or endorsed by Bose Corporation.
