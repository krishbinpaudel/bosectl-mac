import BoseKit
import SwiftUI

/// The headphones at a glance: a glass disc with a battery ring, the name,
/// what's playing, the battery level and the settings menu.
struct HeaderView: View {
    let model: AppModel
    let actions: PopoverActions
    @Binding var confirmPowerOff: Bool
    @State private var renaming = false

    private var isAttached: Bool { model.coordinator.session != nil }
    private var battery: Battery.State? { isAttached ? model.snapshot?[Battery.self] : nil }

    var body: some View {
        HStack(spacing: 12) {
            BatteryDisc(battery: battery, active: isAttached)

            VStack(alignment: .leading, spacing: 2) {
                if renaming {
                    NameField(name: model.headphonesName) { name in
                        renaming = false
                        if let name { Task { await model.rename(to: name) } }
                    }
                } else {
                    HeadphonesTitle(model: model)
                        .onTapGesture(count: 2) { if model.canRename { renaming = true } }
                }
                HStack(spacing: 6) {
                    if let battery { BatteryLabel(state: battery) }
                    Text(subtitle)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .contentTransition(.opacity)
                }
                .font(.callout)
            }

            Spacer(minLength: 4)

            SettingsMenu(model: model, actions: actions, confirmPowerOff: $confirmPowerOff) { renaming = true }
        }
        .padding(.horizontal, Panel.inset)
        .padding(.top, 14)
        .padding(.bottom, 10)
    }

    private var subtitle: String {
        if case .attaching = model.coordinator.state { return "Connecting…" }
        let peers = model.snapshot?[PairedDevices.self]?.peers ?? []
        let source = model.snapshot?[AudioSource.self]?.activeAddress
        let playing = peers.first { $0.address == source && (!$0.isLocal || model.macAudioAvailable) }
        return PanelText.subtitle(attached: isAttached, playing: playing, connectedCount: model.audioSlotsInUse.count)
    }
}

/// The headphones' name. With several Bose headphones paired it is also the
/// picker that switches between them, like the AirPods menu in Control Center.
struct HeadphonesTitle: View {
    let model: AppModel

    private var name: String {
        model.headphonesName == "Your headphones" ? "Bose Headphones" : model.headphonesName
    }

    var body: some View {
        if model.coordinator.paired.count > 1 {
            Menu {
                Picker("Headphones", selection: Binding(
                    get: { model.coordinator.headphones?.address },
                    set: { address in
                        guard let address else { return }
                        Task { await model.switchHeadphones(to: address) }
                    }
                )) {
                    ForEach(model.coordinator.paired) { headphones in
                        Text(PanelText.headphonesMenuItem(name: headphones.name,
                                                          available: model.coordinator.isAvailable(headphones)))
                            .tag(Optional(headphones.address))
                    }
                }
                .pickerStyle(.inline)
            } label: {
                HStack(spacing: 4) {
                    label
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
                .contentShape(Rectangle())
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .fixedSize(horizontal: false, vertical: true)
            .help("Choose headphones")
            .accessibilityLabel("Headphones: \(name)")
            .accessibilityHint("Choose which headphones BoseBuddy controls")
        } else {
            label
        }
    }

    private var label: some View {
        Text(name)
            .font(.title3.weight(.semibold))
            .lineLimit(1)
            .truncationMode(.tail)
    }
}

/// Edits the headphones' name in place of the title, like renaming in Finder:
/// Return or clicking away saves, Escape cancels.
struct NameField: View {
    let name: String
    /// The new name, or nil when cancelled or unchanged.
    let finish: (String?) -> Void

    @State private var draft = ""
    @State private var done = false
    @FocusState private var focused: Bool

    var body: some View {
        TextField("Headphones name", text: $draft)
            .textFieldStyle(.plain)
            .font(.title3.weight(.semibold))
            .focused($focused)
            .onAppear {
                draft = name
                focused = true
            }
            .onChange(of: draft) { _, value in
                // Keep within what the headphones accept, as the user types.
                if value.utf8.count > ProductInfo.maxNameBytes, let bytes = ProductInfo.encodedName(value) {
                    draft = String(decoding: bytes, as: UTF8.self)
                }
            }
            .onSubmit { commit() }
            .onExitCommand { end(nil) }
            .onChange(of: focused) { _, isFocused in if !isFocused { commit() } }
            .padding(.horizontal, 4)
            .padding(.vertical, 1)
            .background(RoundedRectangle(cornerRadius: 5).fill(Color.primary.opacity(0.08)))
            .padding(.horizontal, -4)
            .accessibilityLabel("Headphones name")
    }

    private func commit() {
        let trimmed = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        end(trimmed.isEmpty || trimmed == name ? nil : trimmed)
    }

    /// Return then focus loss would otherwise both finish.
    private func end(_ result: String?) {
        guard !done else { return }
        done = true
        finish(result)
    }
}

/// The headphone glyph on glass, ringed by the battery level. While charging,
/// a highlight travels around the ring and a pulsing bolt sits on it.
struct BatteryDisc: View {
    let battery: Battery.State?
    let active: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var charging: Bool { battery?.charging == true }

    var body: some View {
        ZStack {
            Image(systemName: "headphones")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(active ? Color.primary : Color.secondary)
                .frame(width: 34, height: 34)
                .glassEffect(.regular, in: .circle)
            Circle()
                .stroke(Color.primary.opacity(0.08), lineWidth: 2.5)
            Circle()
                .trim(from: 0, to: CGFloat(battery?.percent ?? 0) / 100)
                .stroke(ringColor, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.smooth, value: battery?.percent)
            if charging && !reduceMotion {
                ChargingSweep()
            }
            if charging {
                Image(systemName: "bolt.fill")
                    .font(.system(size: 7, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 14, height: 14)
                    .background(Circle().fill(Color.green))
                    .overlay(Circle().stroke(Color(nsColor: .windowBackgroundColor), lineWidth: 1.5))
                    .symbolEffect(.pulse, options: .repeating, isActive: !reduceMotion)
                    .offset(x: 14, y: 14)
                    .transition(.scale.combined(with: .opacity))
            }
        }
        .frame(width: 40, height: 40)
        .animation(.spring(duration: 0.35), value: charging)
        .accessibilityHidden(true)
    }

    private var ringColor: Color {
        guard let battery else { return .clear }
        if battery.charging { return .green }
        switch battery.percent {
        case ..<11: return .red
        case ..<21: return .orange
        default: return .green
        }
    }
}

/// A short bright arc that travels around the battery ring. Driven by the
/// display clock only while shown, so it costs nothing when not charging or
/// when the panel is closed.
struct ChargingSweep: View {
    static let period: Double = 1.8

    var body: some View {
        TimelineView(.animation) { context in
            let phase = context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: Self.period) / Self.period
            Circle()
                .trim(from: 0, to: 0.22)
                .stroke(
                    AngularGradient(colors: [Color.green.opacity(0), Color.white.opacity(0.95)],
                                    center: .center, startAngle: .degrees(0), endAngle: .degrees(0.22 * 360)),
                    style: StrokeStyle(lineWidth: 2.5, lineCap: .round)
                )
                .rotationEffect(.degrees(phase * 360 - 90))
                .blendMode(.plusLighter)
        }
    }
}

struct BatteryLabel: View {
    let state: Battery.State

    var body: some View {
        HStack(spacing: 3) {
            if state.charging {
                Image(systemName: "bolt.fill")
                    .font(.caption)
                    .foregroundStyle(.green)
                    .symbolEffect(.pulse, options: .repeating)
                    .transition(.opacity)
            }
            Text("\(state.percent)%")
                .fontWeight(.semibold)
                .monospacedDigit()
                .contentTransition(.numericText())
        }
        .foregroundStyle(state.percent <= 10 && !state.charging ? .red : .primary)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Battery")
        .accessibilityValue("\(state.percent) percent\(state.charging ? ", charging" : "")")
    }
}
