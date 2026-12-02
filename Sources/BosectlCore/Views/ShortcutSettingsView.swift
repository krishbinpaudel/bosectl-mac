import AppKit
import BoseSystem
import SwiftUI

/// Choose the global shortcut that cycles noise modes.
public struct ShortcutSettingsView: View {
    public static let size = CGSize(width: 360, height: 220)

    let model: AppModel
    let done: () -> Void
    @State private var recording = false
    @State private var hint: String?
    @State private var monitor: Any?

    public init(model: AppModel, done: @escaping () -> Void) {
        self.model = model
        self.done = done
    }

    private var current: GlobalShortcut? { model.preferences.modeShortcut }

    public var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Noise Mode Shortcut").font(.headline)
            Text("Switches to the next noise mode from any app.")
                .font(.callout)
                .foregroundStyle(.secondary)

            Button(action: startRecording) {
                Text(recording ? "Type the new shortcut…" : current?.symbols ?? "Off")
                    .font(.system(.title3, design: .rounded).weight(.medium))
                    .frame(maxWidth: .infinity, minHeight: 36)
            }
            .buttonStyle(.bordered)
            .help("Click, then press the keys you want")

            Group {
                if let hint {
                    Text(hint).foregroundStyle(.orange)
                } else if model.modeShortcutTaken, let current {
                    Text("\(current.symbols) is already used by another app. Choose a different one.")
                        .foregroundStyle(.orange)
                } else {
                    Text("Click the shortcut to change it. Include ⌘, ⌃ or ⌥.")
                        .foregroundStyle(.secondary)
                }
            }
            .font(.caption)
            .fixedSize(horizontal: false, vertical: true)

            HStack {
                Button("Turn Off") { apply(nil) }
                    .disabled(current == nil && !recording)
                Button("Reset to \(GlobalShortcut.cycleModesDefault.symbols)") { apply(.cycleModesDefault) }
                    .disabled(current == .cycleModesDefault && !recording)
                Spacer()
                Button("Done") { stopRecording(); done() }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: Self.size.width, height: Self.size.height)
        .onDisappear(perform: stopRecording)
    }

    private func startRecording() {
        guard !recording else { return }
        recording = true
        hint = nil
        model.suspendModeShortcut()
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if event.keyCode == 53, event.modifierFlags.intersection([.command, .control, .option]).isEmpty {
                stopRecording()   // Esc cancels
                return nil
            }
            let shortcut = GlobalShortcut(keyCode: UInt32(event.keyCode), modifiers: event.modifierFlags)
            if shortcut.isUsable {
                apply(shortcut)
            } else {
                hint = "Include ⌘, ⌃ or ⌥ so the shortcut doesn't get in the way of typing."
            }
            return nil
        }
    }

    private func stopRecording() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        if recording {
            recording = false
            model.resumeModeShortcut()
        }
    }

    private func apply(_ shortcut: GlobalShortcut?) {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        recording = false
        hint = nil
        model.setModeShortcut(shortcut)
    }
}
