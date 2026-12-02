# Hardware checklist

Run before each release, on real headphones (reference: Bose QC Headphones,
product ID `0x4075`). Start from a fresh `make install`. Keep Console open
filtered to subsystem `com.bosebuddy.app` to see what happens.

Mark each item ✅ / ❌ and note anything odd.

1. **Launch while connected.** Headphones already connected to the Mac and an
   iPhone. Launch BoseBuddy. It attaches (menu bar shows battery), and
   *neither* device's audio drops.
2. **Battery and charging.** Panel and menu bar show the same percentage as the
   Bose app. Plug in the charger: the bolt appears (open/close the panel).
3. **Every mode.** Select each noise-control mode. The headphones announce it
   and the chip stays selected. Change mode with the headphone button: the
   panel follows (if it doesn't within a few seconds, note "no mode
   notification").
4. **EQ.** Set each band to its minimum and maximum. Drag a slider quickly back
   and forth: it settles on the final value with no lag or snap-back.
5. **Sidetone.** On a call, try Off / High / Med / Low. Confirm *High* is the
   loudest (if inverted, the label order is wrong).
6. **Multipoint.** Turn it off, then on. The device list updates.
7. **Connect / disconnect each peer.** For each non-Mac device: Disconnect,
   then Connect. Status text and green dot follow.
8. **Third device with both slots full.**
   - Default: *Switch* on a third device drops the non-Mac device and connects
     the third.
   - With **Ask Which Device to Disconnect** on: the chooser lists both slot
     holders; pick one; the third device connects.
9. **Mac audio.** On *This Mac*: Disconnect (Mac output disappears from Sound
   settings), then Connect audio (it comes back within ~5 s).
10. **Pairing mode.** Gear → Pair New Device. The banner shows and the
    headphones become discoverable from a phone.
11. **Out of range.** Walk away until the link drops: the panel shows the
    "Bluetooth connection lost" banner without hanging. Walk back and
    reconnect the headphones to the Mac: BoseBuddy reattaches by itself.
12. **Sleep / wake.** Sleep the Mac for a minute with the headphones on. On
    wake, BoseBuddy reattaches if macOS reconnects the headphones.
13. **Power off.** Gear → Power Off Headphones… → Power Off. The headphones
    turn off; BoseBuddy shows Not connected.
14. **Diagnostics.** Gear → Save Diagnostic Report…. Within about a minute a
    `bosectl-report-<date>.zip` appears on the Desktop and Finder shows it;
    its `summary.txt` lists product ID, firmware and capability source, and
    the controls come back afterwards.
15. **Reconnect.** Gear → Reconnect. BoseBuddy closes and reopens the control
    link and shows the headphones again within a few seconds.
16. **Panel responsiveness.** Open the panel and immediately click a mode. It
    switches within about a second. (If it lags ~3 s, the mode list isn't
    sending a terminal reply; note it.)
17. **Probe.** `make probe` with the headphones connected; commit the JSON
    under `docs/devices/`. For a new product, check that the blocks decoded
    from `discoveryRaw["0.2"]` match the blocks whose `N.1` reply isn't
    error 03 (see `FunctionBlockListing`).
18. **Noise cancelling.** Toggle it off and on; drag strength Less → More and
    hear the difference. The number follows the slider.
19. **Immersive Audio.** Off / Still / Motion each audibly change the sound.
20. **Shortcut button.** Pick each action in the panel, then press and hold the
    button on the headphones to confirm it does that.
21. **Live updates.** With the panel open, press the Shortcut button (cycling
    Immersive Audio): the control follows within ~2 s.
22. **Spotlight.** Type “Set Bose ANC off” and run it.
