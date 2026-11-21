import AppKit
import BoseKit
import CoreBluetooth
import SwiftUI

/// First-run setup: welcome, Bluetooth permission, connect, done.
public struct OnboardingView: View {
    public static let size = CGSize(width: 520, height: 600)

    let model: AppModel
    let onFinish: () -> Void

    @State private var step = 0
    @State private var connecting = false
    @State private var connectError: String?
    @State private var authorization = CBCentralManager.authorization

    public init(model: AppModel, onFinish: @escaping () -> Void) {
        self.model = model
        self.onFinish = onFinish
    }

    public var body: some View {
        VStack(spacing: 0) {
            header
            Group {
                switch step {
                case 0: welcomeStep
                case 1: permissionStep
                case 2: connectStep
                default: readyStep
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .padding(.horizontal, 30)
            .padding(.vertical, 24)
            footer
        }
        .frame(width: Self.size.width, height: Self.size.height)
        // Permission can change in System Settings; re-read it when we come back.
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in
            authorization = CBCentralManager.authorization
        }
    }

    private var isConnected: Bool { model.coordinator.session != nil }

    // MARK: - Header and footer

    private var header: some View {
        HStack(spacing: 12) {
            Image(systemName: "headphones")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(Color.accentColor)
                .frame(width: 40, height: 40)
                .glassEffect(.regular, in: .rect(cornerRadius: 11))
            VStack(alignment: .leading, spacing: 1) {
                Text("BoseBuddy").font(.headline)
                Text("Setup").font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            HStack(spacing: 6) {
                ForEach(0..<4, id: \.self) { index in
                    Capsule()
                        .fill(index == step ? Color.accentColor : Color.primary.opacity(0.12))
                        .frame(width: index == step ? 18 : 7, height: 7)
                        .animation(.easeInOut(duration: 0.2), value: step)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Step \(step + 1) of 4")
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 14)
    }

    private var footer: some View {
        HStack(spacing: 12) {
            if step > 0, step < 3 {
                Button("Back") { withAnimation { step -= 1 } }
                    .buttonStyle(.borderless)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if step < 3 {
                Button("Skip setup") { onFinish() }
                    .buttonStyle(.borderless)
                    .foregroundStyle(.secondary)
            }
        }
        .font(.callout)
        .padding(.horizontal, 22)
        .padding(.vertical, 12)
    }

    // MARK: - Steps

    private var welcomeStep: some View {
        VStack(alignment: .leading, spacing: 14) {
            title("Your Bose headphones,\nin the menu bar.")
            body("Control your QuietComfort headphones without the phone app, a Bose account, or the cloud.")
            VStack(alignment: .leading, spacing: 12) {
                feature("point.3.connected.trianglepath.dotted", "Switch audio devices",
                        "Connect, disconnect, or switch between the devices paired to your headphones.")
                feature("wave.3.right", "Works with your Mac",
                        "Uses the Mac’s normal Bluetooth connection, so the headphones never need re-pairing in BoseBuddy.")
                feature("battery.75percent", "Battery, modes, EQ",
                        "See battery and active audio, switch noise-control modes, adjust EQ, and more.")
            }
            .glassCard()
            Label("Unsigned build — macOS may ask you to confirm the first launch. That’s expected.",
                  systemImage: "lock.shield")
                .font(.caption)
                .foregroundStyle(.tertiary)
            Spacer()
            primary("Get started") { withAnimation { step = 1 } }
        }
    }

    private var permissionStep: some View {
        VStack(alignment: .leading, spacing: 14) {
            title("Allow Bluetooth.")
            body("BoseBuddy talks to your headphones directly over Bluetooth. macOS needs your permission the first time.")
            HStack(spacing: 9) {
                Image(systemName: permission.symbol).foregroundStyle(permission.tint)
                Text(permission.text)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .glassCard()
            Footnote("If you don’t see the prompt, open System Settings → Privacy & Security → Bluetooth and switch BoseBuddy on.")
            Spacer()
            primary("Continue") { withAnimation { step = 2 } }
        }
    }

    private var permission: (symbol: String, tint: Color, text: String) {
        switch authorization {
        case .allowedAlways:
            ("checkmark.circle.fill", .green, "Bluetooth access is granted.")
        case .denied:
            ("exclamationmark.triangle.fill", .orange,
             "Bluetooth access is off. Enable BoseBuddy in System Settings → Privacy & Security → Bluetooth.")
        case .restricted:
            ("lock.fill", .orange, "Bluetooth is restricted on this Mac.")
        default:
            ("hand.raised.fill", .accentColor,
             "You’ll see a macOS prompt when BoseBuddy first connects to the headphones. Choose Allow.")
        }
    }

    private var connectStep: some View {
        VStack(alignment: .leading, spacing: 14) {
            title("Connect this Mac.")
            body("BoseBuddy uses the Mac’s Bluetooth connection. Connect the headphones from the side button or the Bose app on your phone.")
            VStack(alignment: .leading, spacing: 10) {
                numbered(1, "Press the Bluetooth button on the headphones to switch the connection to this Mac.")
                numbered(2, "Or open the Bose app on your iPhone, iPad, or Android device and select this Mac.")
                numbered(3, "Come back and click Connect.")
            }
            .glassCard()

            if isConnected {
                status("checkmark.circle.fill", .green,
                       "Connected to \(model.snapshot?[ProductInfo.self]?.name ?? model.coordinator.headphones?.name ?? "the headphones").")
            } else if connecting {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("Connecting to the headphones…").font(.callout).foregroundStyle(.secondary)
                }
            } else if let connectError {
                status("exclamationmark.triangle.fill", .orange, connectError)
            }

            Spacer()
            HStack(spacing: 10) {
                if isConnected {
                    primary("Continue") { withAnimation { step = 3 } }
                } else {
                    primary(connecting ? "Connecting…" : "Connect") { connect() }
                        .disabled(connecting)
                }
            }
            Footnote("You can do this later — BoseBuddy will show the same steps in its menu.")
        }
    }

    private var readyStep: some View {
        VStack(alignment: .leading, spacing: 14) {
            title("You’re all set.")
            body("BoseBuddy lives in the menu bar. Click the Bose logo any time to switch devices, change modes, or connect this Mac’s audio.")
            HStack(spacing: 10) {
                Group {
                    if let icon = Bundle.main.image(forResource: "MenuIcon") {
                        Image(nsImage: icon).resizable().interpolation(.high).frame(width: 22, height: 22)
                    } else {
                        Image(systemName: "headphones")
                    }
                }
                .frame(width: 38, height: 38)
                .glassEffect(.regular, in: .rect(cornerRadius: 9))
                Text("Look for this icon in the menu bar, next to the battery percentage.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .glassCard()
            Spacer()
            primary("Finish") { onFinish() }
        }
    }

    // MARK: - Helpers

    private func connect() {
        guard !connecting else { return }
        connecting = true
        connectError = nil
        Task {
            await model.connect()
            connecting = false
            if isConnected {
                withAnimation { step = 3 }
            } else {
                connectError = model.message?.text
                    ?? "Couldn’t connect. Make sure the headphones are paired with this Mac and turned on."
            }
        }
    }

    private func title(_ text: String) -> some View {
        Text(text).font(.system(size: 26, weight: .semibold)).fixedSize(horizontal: false, vertical: true)
    }

    private func body(_ text: String) -> some View {
        Text(text).font(.body).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }

    private func primary(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Text(title).frame(minWidth: 100) }
            .buttonStyle(.glassProminent)
            .controlSize(.large)
    }

    private func feature(_ symbol: String, _ title: String, _ detail: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: symbol).foregroundStyle(Color.accentColor).frame(width: 20)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.callout.weight(.semibold))
                Text(detail).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func numbered(_ number: Int, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 9) {
            Text("\(number)")
                .font(.caption.weight(.bold))
                .foregroundStyle(.white)
                .frame(width: 18, height: 18)
                .background(Circle().fill(Color.accentColor))
            Text(text).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func status(_ symbol: String, _ tint: Color, _ text: String) -> some View {
        Label {
            Text(text).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: symbol).foregroundStyle(tint)
        }
    }
}
