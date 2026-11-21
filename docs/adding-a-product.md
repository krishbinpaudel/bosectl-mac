# Supporting another Bose product

BoseBuddy works with Bose headphones it has never seen: when the product ID
has no profile, the session reads the headphones' list of function blocks
(0.2), sends a read-only `get` to every address a feature knows within those
blocks (`CapabilityResolver`), and turns on each feature whose addresses
answered. Nothing is written during discovery. Headphones that don't list
their blocks get the same sweep over every block.

## What to expect by generation

| Headphones | Status | What works |
|---|---|---|
| QC Headphones (2023, 0x4075) | Profile, verified | Everything in the panel except Immersive Audio and the Shortcut button, which it lacks |
| QC 2 / QC Ultra-generation headphones (0x4083) | Profile, verified | Everything, including Immersive Audio, the Shortcut button and noise-cancelling strength |
| Other products with noise-control modes (QC Ultra Earbuds, QC Earbuds II, …) | Discovered | Each feature the headphones answer for. The mode-record layout is detected from the records (typed slots → QC 2 layout) |
| QC35 / QC35 II | Discovered | Battery, name, devices, multipoint, power, and noise cancelling as Off / Low / High (1.6, format from based-connect, unverified here) |
| NC700 and others whose only noise control is 1.5 | Discovered, partial | Everything except noise cancelling: 1.5 reads `[steps, level, flags]` (verified on a QC 2, where it mirrors 31.10) but the QC 2 rejects writes to it, so the write format is unknown |

Any product: a `bose-probe dump` (below) is what turns "discovered" into
"verified". Send one in an issue if your headphones aren't listed.

A profile makes a product faster to connect and fixes what a sweep can't
know (channel, mode-record layout, charging address, quirks). Adding one is
data, not code:

1. Connect the headphones to the Mac and quit BoseBuddy (the headphones
   allow one control channel at a time).
2. `swift run bose-probe dump` — writes `docs/devices/probe-<time>.json`
   with the product ID, channel, firmware and every function's reply.
3. For anything unclear, change the setting on the headphones or in the Bose
   app between two reads: `swift run bose-probe diff <f.n>`.
4. Add a `ProductProfile` in `Sources/BoseKit/Core/ProductProfile.swift`
   and list it in `ProductProfiles.known`. Seed it with the functions that
   answered in the dump (an "operator not supported" or "invalid data" reply
   still means the function exists).
5. Add a test in `Tests/BoseKitTests/ProfileTests.swift` that decodes the
   captured replies, then run `make test`.

Several Bose headphones can be paired at once. BoseBuddy controls one at a
time; the name in the panel header becomes a picker, and the choice is
remembered for automatic connection.
