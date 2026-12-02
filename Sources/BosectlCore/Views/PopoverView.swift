import BoseKit
import BoseSystem
import SwiftUI

/// App-level actions the popover can trigger but doesn't own.
public struct PopoverActions {
    public var openSetupGuide: @MainActor () -> Void
    public var openBluetoothSettings: @MainActor () -> Void
    public var quit: @MainActor () -> Void
    public var openShortcutSettings: @MainActor () -> Void

    public init(openSetupGuide: @escaping @MainActor () -> Void = {},
                openBluetoothSettings: @escaping @MainActor () -> Void = {},
                quit: @escaping @MainActor () -> Void = {},
                openShortcutSettings: @escaping @MainActor () -> Void = {}) {
        self.openSetupGuide = openSetupGuide
        self.openBluetoothSettings = openBluetoothSettings
        self.quit = quit
        self.openShortcutSettings = openShortcutSettings
    }
}

/// The menu bar panel: who you're connected to, how much you hear, which
/// devices hold the headphones, and (folded away) the sound settings.
public struct PopoverView: View {
    public static let width = Panel.width
    public static let maxHeight = Panel.maxHeight

    let model: AppModel
    let actions: PopoverActions
    @State private var confirmPowerOff = false

    public init(model: AppModel, actions: PopoverActions) {
        self.model = model
        self.actions = actions
    }

    public var body: some View {
        VStack(spacing: 0) {
            HeaderView(model: model, actions: actions, confirmPowerOff: $confirmPowerOff)
            Banners(model: model)
            ViewThatFits(in: .vertical) {
                sections
                ScrollView(.vertical) { sections }.scrollIndicators(.never)
            }
        }
        .frame(width: Self.width)
        .frame(maxHeight: Self.maxHeight)
        .alert("Power off headphones?", isPresented: $confirmPowerOff) {
            Button("Cancel", role: .cancel) {}
            Button("Power Off", role: .destructive) { Task { await model.powerOff() } }
        } message: {
            Text("The headphones will turn off and disconnect from every device.")
        }
    }

    @ViewBuilder
    private var sections: some View {
        VStack(spacing: 0) {
            if let snapshot = model.snapshot, model.coordinator.session != nil {
                connected(snapshot)
                    .fadeIn()
            } else {
                ConnectPrompt(model: model)
                    .fadeIn()
            }
            if model.preferences.showCommandTip {
                SectionDivider()
                CommandTip(preferences: model.preferences)
            }
        }
        .padding(.bottom, 6)
    }

    @ViewBuilder
    private func connected(_ snapshot: DeviceSnapshot) -> some View {
        if snapshot.phase != .ready, snapshot[NoiseModes.self] == nil {
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("Reading your headphones…").foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(Panel.inset)
        }
        if snapshot.has(NoiseModes.self) || snapshot.has(ClassicNoiseCancelling.self) {
            SectionDivider()
            ModesSection(model: model, snapshot: snapshot)
        }
        if snapshot.has(PairedDevices.self) {
            SectionDivider()
            DevicesSection(model: model, snapshot: snapshot)
        }
        if snapshot.has(Equalizer.self) || snapshot.has(Sidetone.self) {
            SectionDivider()
            SoundSection(model: model, snapshot: snapshot)
        }
    }
}

/// Shown when no session is attached.
struct ConnectPrompt: View {
    let model: AppModel

    private var isAttaching: Bool {
        if case .attaching = model.coordinator.state { return true }
        return false
    }

    var body: some View {
        VStack(spacing: 12) {
            Text("Switch the headphones to this Mac with their Bluetooth button or the Bose app, then connect.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            Button {
                Task { await model.connect() }
            } label: {
                Label(isAttaching ? "Connecting…" : "Connect", systemImage: "link")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.glassProminent)
            .controlSize(.large)
            .disabled(isAttaching)
        }
        .padding(Panel.inset)
    }
}

/// Points people at the Spotlight / Siri commands until they dismiss it.
struct CommandTip: View {
    let preferences: Preferences

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            Text("Try \(Text("“bosectl ANC off”").fontWeight(.medium).foregroundStyle(.primary)) in Spotlight or Siri.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 4)
            Button {
                preferences.showCommandTip = false
            } label: {
                Image(systemName: "xmark").font(.caption2.weight(.bold)).foregroundStyle(.tertiary)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Dismiss tip")
        }
        .padding(.horizontal, Panel.inset)
        .padding(.vertical, 10)
    }
}
