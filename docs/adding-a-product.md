# Supporting another Bose product

BoseBuddy works with Bose headphones it has never seen: when the product ID
has no profile, the session sends a read-only `get` to every address a
feature knows (`CapabilityResolver.sweep`) and turns on each feature whose
addresses answered. Nothing is written during discovery.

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
