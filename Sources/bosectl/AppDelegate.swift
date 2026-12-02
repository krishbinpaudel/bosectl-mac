import AppIntents
import AppKit
import BosectlCore
import BoseKit
import BoseSystem
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var model: AppModel?
    private var statusItem: StatusItemController?
    private var onboardingWindow: NSWindow?
    private var shortcutWindow: NSWindow?
    private let modeHUD = ModeHUD()

    func applicationDidFinishLaunching(_ notification: Notification) {
        if let index = CommandLine.arguments.firstIndex(of: "--snapshot") {
            let path = CommandLine.arguments.indices.contains(index + 1)
                ? CommandLine.arguments[index + 1] : "/tmp/bosebuddy-snapshot.png"
            Task { await renderSnapshot(to: path) }
            return
        }

        Log.enableFileLogging()
        Preferences.importLegacySettings(from: UserDefaults(suiteName: Preferences.legacyDomain), into: .standard)
        let preferences = Preferences()
        let environment = LiveHeadphoneEnvironment()
        let coordinator = ConnectionCoordinator(environment: environment, preferences: preferences)
        // For the Hammerspoon helper in extras/hammerspoon: which headphones are ours.
        coordinator.onPairedChanged = { HeadphonesList.publish($0) }
        let model = AppModel(preferences: preferences, coordinator: coordinator, environment: environment)
        model.batteryNotifier = SystemBatteryNotifier()
        model.onModeShortcut = { [weak self, weak model] in
            guard let model else { return }
            Task { self?.modeHUD.show(await model.cycleNoiseMode()) }
        }
        model.enableModeShortcut()
        if CommandLine.arguments.contains("--test-low-battery-notification") {
            Task { await model.postTestLowBatteryNotification() }
        }
        self.model = model
        // Spotlight / Siri / Shortcuts actions run in this process against this model.
        AppDependencyManager.shared.add(dependency: model)
        Task { await Self.keepShortcutParametersCurrent(model) }
        statusItem = StatusItemController(model: model, actions: PopoverActions(
            openSetupGuide: { [weak self] in self?.showOnboarding() },
            openBluetoothSettings: { Self.openBluetoothSettings() },
            quit: { NSApp.terminate(nil) },
            openShortcutSettings: { [weak self] in self?.showShortcutSettings() }
        ))
        Log.record("bosectl \(Bundle.main.shortVersion) launched")

        if preferences.hasCompletedOnboarding {
            coordinator.start()
        } else {
            showOnboarding()
        }
    }

    // MARK: - Onboarding

    private func showShortcutSettings() {
        guard let model else { return }
        if let shortcutWindow {
            shortcutWindow.makeKeyAndOrderFront(nil)
            NSApp.activate()
            return
        }
        let view = ShortcutSettingsView(model: model) { [weak self] in self?.shortcutWindow?.close() }
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: ShortcutSettingsView.size),
                              styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.title = "Keyboard Shortcut"
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: view)
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate()
        shortcutWindow = window
    }

    private func showOnboarding() {
        guard let model else { return }
        if let onboardingWindow {
            onboardingWindow.makeKeyAndOrderFront(nil)
            NSApp.activate()
            return
        }
        // Setup's Connect step attaches on demand; automatic attach starts on finish.
        let view = OnboardingView(model: model) { [weak self] in self?.finishOnboarding() }
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: OnboardingView.size),
                              styleMask: [.titled, .closable, .fullSizeContentView],
                              backing: .buffered, defer: false)
        window.title = "Welcome to bosectl"
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: view)
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate()
        onboardingWindow = window
    }

    private func finishOnboarding() {
        guard let model else { return }
        model.preferences.hasCompletedOnboarding = true
        onboardingWindow?.close()
        onboardingWindow = nil
        model.coordinator.start()
        statusItem?.showPanel()
    }

    private static func openBluetoothSettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Bluetooth") else { return }
        NSWorkspace.shared.open(url)
    }

    // MARK: - Snapshot

    /// Renders the panel against preview data, for docs and visual review.
    private func renderSnapshot(to path: String) async {
        let model = AppModel.preview()
        model.coordinator.start()
        await Self.waitUntilReady(model)
        let hosting = NSHostingView(rootView: PopoverView(model: model, actions: PopoverActions())
            .fixedSize(horizontal: false, vertical: true))
        hosting.frame.size = hosting.fittingSize
        let window = NSWindow(contentRect: hosting.frame, styleMask: [.titled, .fullSizeContentView],
                              backing: .buffered, defer: false)
        window.titlebarAppearsTransparent = true
        window.contentView = hosting
        window.center()
        window.orderFrontRegardless()
        // Give the window server time to composite the first frame. This is a
        // render settle for screen capture, not a wait on device state.
        try? await Task.sleep(for: .milliseconds(800))
        // Glass is composited by the window server, so prefer capturing the
        // real window (needs Screen Recording permission); otherwise fall back
        // to the view's backing store, which omits glass surfaces.
        if !Self.captureWindow(window.windowNumber, to: path) {
            Self.captureBackingStore(of: hosting, to: path)
        }
        print("snapshot: \(path)")
        NSApp.terminate(nil)
    }
}

extension AppDelegate {
    /// Phrases like "Set Bose to Aware" are built from the live modes and
    /// devices; re-register them whenever those change.
    fileprivate static func keepShortcutParametersCurrent(_ model: AppModel) async {
        struct Vocabulary: Equatable {
            var modes: [String]
            var devices: [String]
        }
        let changes = Observations {
            Vocabulary(modes: model.availableModes.map(\.name), devices: model.availablePeers.map(\.displayName))
        }
        var last: Vocabulary?
        for await vocabulary in changes where vocabulary != last {
            last = vocabulary
            BosectlShortcuts.updateAppShortcutParameters()
        }
    }

    /// Resumes when the model's session reaches `.ready`, driven by observation.
    fileprivate static func waitUntilReady(_ model: AppModel) async {
        for await phase in Observations({ model.snapshot?.phase }) where phase == .ready { return }
    }

    fileprivate static func captureWindow(_ windowNumber: Int, to path: String) -> Bool {
        let capture = Process()
        capture.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        capture.arguments = ["-x", "-o", "-l\(windowNumber)", path]
        capture.standardError = FileHandle.nullDevice
        guard (try? capture.run()) != nil else { return false }
        capture.waitUntilExit()
        return capture.terminationStatus == 0 && FileManager.default.fileExists(atPath: path)
    }

    fileprivate static func captureBackingStore(of view: NSView, to path: String) {
        guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
    }
}

extension Bundle {
    var shortVersion: String { object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev" }
}
