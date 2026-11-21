import AppKit

// BoseBuddy is a menu bar app (no Dock icon). The one launch flag is
// `--snapshot <path>`, which renders the panel against preview data to a PNG.

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    app.run()
}
