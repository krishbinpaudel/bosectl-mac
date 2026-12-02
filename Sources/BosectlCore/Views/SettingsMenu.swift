import AppKit
import BoseKit
import SwiftUI

/// The gear menu.
struct SettingsMenu: View {
    let model: AppModel
    let actions: PopoverActions
    @Binding var confirmPowerOff: Bool
    var rename: () -> Void = {}

    private var isConnected: Bool { model.coordinator.session != nil }

    var body: some View {
        @Bindable var preferences = model.preferences
        Menu {
            if model.canRename {
                Button("Rename Headphones…", action: rename)
            }
            if isConnected {
                Button("Refresh") { Task { await model.refresh() } }
                if model.snapshot?.has(PairingMode.self) == true {
                    Button("Pair New Device") { Task { await model.enterPairingMode() } }
                }
            }
            Button("Reconnect") { Task { await model.reconnect() } }
            Divider()
            Toggle("Show Battery in Menu Bar", isOn: Binding(
                get: { preferences.showBatteryInMenuBar },
                set: { model.setShowBatteryInMenuBar($0) }
            ))
            Button("Noise Mode Shortcut: \(preferences.modeShortcut?.symbols ?? "Off")…") {
                actions.openShortcutSettings()
            }
            Toggle("Low Battery Notifications", isOn: $preferences.lowBatteryNotifications)
            Toggle("Ask Which Device to Disconnect", isOn: $preferences.confirmBeforeSwitch)
            Toggle("Show Disconnected Devices", isOn: $preferences.showDisconnectedDevices)
            Toggle("Show Unnamed Devices", isOn: $preferences.showUnnamedDevices)
            Toggle("Show Spotlight Tip", isOn: $preferences.showCommandTip)
            Toggle("Launch at Login", isOn: Binding(
                get: { model.launchAtLogin },
                set: { model.setLaunchAtLogin($0) }
            ))
            switch model.hammerspoonStatus {
            case .unavailable:
                EmptyView()
            case .installed:
                // Already in Hammerspoon's config; remove it there to undo.
                Toggle("Show Only While Connected (Hammerspoon)", isOn: .constant(true))
                    .disabled(true)
            case .notInstalled:
                Button("Show Only While Connected (Hammerspoon)") {
                    Task { await model.installHammerspoonHelper() }
                }
            case .outdated:
                Button("Update Hammerspoon Helper") {
                    Task { await model.installHammerspoonHelper() }
                }
            }
            Divider()
            Button("Check for Updates…") { Task { await model.checkForUpdates() } }
                .disabled(model.update == .checking || model.update == .installing)
            Button("Save Diagnostic Report…") { Task { await model.saveDiagnosticReport() } }
                .disabled(model.reportProgress != nil)
            Button("Setup Guide…") { actions.openSetupGuide() }
            Button("Open Bluetooth Settings") { actions.openBluetoothSettings() }
            let autoOff = model.snapshot?[AutoOff.self]
            let canPowerOff = model.snapshot?.has(Power.self) == true
            if autoOff != nil || canPowerOff { Divider() }
            if let autoOff {
                Picker("Auto-Off", selection: Binding(
                    get: { autoOff.minutes },
                    set: { minutes in Task { await model.setAutoOff(minutes: minutes) } }
                )) {
                    // Keep a value set elsewhere visible even if it isn't a standard choice.
                    let choices = AutoOff.choices.contains(autoOff.minutes)
                        ? AutoOff.choices : (AutoOff.choices + [autoOff.minutes]).sorted()
                    ForEach(choices, id: \.self) { Text(PanelText.autoOff($0)).tag($0) }
                }
                .pickerStyle(.menu)
                .disabled(model.pending.contains(.autoOff))
            }
            if canPowerOff {
                Button("Power Off Headphones…") { confirmPowerOff = true }
            }
            Divider()
            Button("Quit bosectl") { actions.quit() }
        } label: {
            Image(systemName: "gearshape")
                .font(.system(size: 14, weight: .regular))
                .foregroundStyle(.secondary)
                .frame(width: 26, height: 26)
                .hoverHighlight()
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .accessibilityLabel("Settings")
    }
}
