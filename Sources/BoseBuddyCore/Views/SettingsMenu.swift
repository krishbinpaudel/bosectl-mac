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
            Toggle("Ask Which Device to Disconnect", isOn: $preferences.confirmBeforeSwitch)
            Toggle("Show Disconnected Devices", isOn: $preferences.showDisconnectedDevices)
            Toggle("Show Unnamed Devices", isOn: $preferences.showUnnamedDevices)
            Toggle("Show Spotlight Tip", isOn: $preferences.showCommandTip)
            Toggle("Launch at Login", isOn: Binding(
                get: { model.launchAtLogin },
                set: { model.setLaunchAtLogin($0) }
            ))
            Divider()
            Button("Copy Diagnostics") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(model.copyDiagnostics(), forType: .string)
            }
            Button("Setup Guide…") { actions.openSetupGuide() }
            Button("Open Bluetooth Settings") { actions.openBluetoothSettings() }
            if model.snapshot?.has(Power.self) == true {
                Divider()
                Button("Power Off Headphones…") { confirmPowerOff = true }
            }
            Divider()
            Button("Quit BoseBuddy") { actions.quit() }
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
