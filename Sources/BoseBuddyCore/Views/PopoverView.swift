import BoseKit
import SwiftUI

/// App-level actions the popover can trigger but doesn't own.
public struct PopoverActions {
    public var openSetupGuide: @MainActor () -> Void
    public var openBluetoothSettings: @MainActor () -> Void
    public var quit: @MainActor () -> Void

    public init(openSetupGuide: @escaping @MainActor () -> Void = {},
                openBluetoothSettings: @escaping @MainActor () -> Void = {},
                quit: @escaping @MainActor () -> Void = {}) {
        self.openSetupGuide = openSetupGuide
        self.openBluetoothSettings = openBluetoothSettings
        self.quit = quit
    }
}

/// The menu bar panel.
public struct PopoverView: View {
    public static let width: CGFloat = 360
    public static let maxHeight: CGFloat = 600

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
                .padding(.horizontal, 14)
                .padding(.top, 14)
                .padding(.bottom, 10)
            Banners(model: model)
            ViewThatFits(in: .vertical) {
                content
                ScrollView(.vertical) { content }.scrollIndicators(.never)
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

    private var content: some View {
        GlassEffectContainer(spacing: 12) {
            VStack(spacing: 12) {
                if let snapshot = model.snapshot, model.coordinator.session != nil {
                    connected(snapshot)
                } else {
                    ConnectPrompt(model: model)
                }
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 14)
        }
    }

    @ViewBuilder
    private func connected(_ snapshot: DeviceSnapshot) -> some View {
        if snapshot.phase != .ready, snapshot[Battery.self] == nil {
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("Reading the headphones…").foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassCard()
        }
        if snapshot.has(PairedDevices.self) { DevicesSection(model: model, snapshot: snapshot) }
        if snapshot.has(NoiseModes.self) { ModesSection(model: model, snapshot: snapshot) }
        if snapshot.has(Equalizer.self) || snapshot.has(Sidetone.self) {
            SoundSection(model: model, snapshot: snapshot)
        }
        if let firmware = snapshot[ProductInfo.self]?.firmware, !firmware.isEmpty {
            Footnote("Firmware \(firmware)")
                .frame(maxWidth: .infinity)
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
            Image(systemName: "headphones")
                .font(.system(size: 30, weight: .regular))
                .foregroundStyle(.secondary)
            Text("Connect your headphones")
                .font(.headline)
            Text("Connect the headphones from the side button or the Bose app on your phone, then click Connect.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            Button {
                Task { await model.connect() }
            } label: {
                Text(isAttaching ? "Connecting…" : "Connect").frame(minWidth: 120)
            }
            .buttonStyle(.glassProminent)
            .controlSize(.large)
            .disabled(isAttaching)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .glassCard()
    }
}
