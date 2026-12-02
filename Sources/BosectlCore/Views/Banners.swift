import BoseKit
import SwiftUI

/// Error and pairing-mode banners under the header.
struct Banners: View {
    let model: AppModel

    var body: some View {
        VStack(spacing: 8) {
            if let progress = model.reportProgress {
                banner(symbol: "doc.text.magnifyingglass", tint: .accentColor,
                       title: "Saving diagnostic report", text: progress, dismiss: nil)
            }
            if let message = model.message ?? linkLossMessage {
                banner(symbol: message.isInfo ? "checkmark.circle.fill" : "exclamationmark.triangle.fill",
                       tint: message.isInfo ? .green : .orange, title: nil, text: message.text) {
                    model.dismissMessage()
                }
            }
            if model.snapshot?[PairingMode.self]?.active == true {
                banner(symbol: "dot.radiowaves.left.and.right", tint: .accentColor,
                       title: "Pairing mode is on",
                       text: "Select the headphones on the device you want to add.", dismiss: nil)
            }
        }
        .padding(.horizontal, Panel.inset)
        .padding(.bottom, hasBanner ? 10 : 0)
    }

    private var hasBanner: Bool {
        model.message != nil || linkLossMessage != nil || model.reportProgress != nil || model.snapshot?[PairingMode.self]?.active == true
    }

    /// Shown after the link drops on its own, until the user reconnects.
    private var linkLossMessage: UserMessage? {
        model.coordinator.session == nil && model.coordinator.lastLinkLoss != nil ? .linkLost : nil
    }

    private func banner(symbol: String, tint: Color, title: String?, text: String,
                        dismiss: (() -> Void)?) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: symbol).foregroundStyle(tint)
            VStack(alignment: .leading, spacing: 2) {
                if let title { Text(title).font(.callout.weight(.semibold)) }
                Text(text)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            if let dismiss {
                Button(action: dismiss) {
                    Image(systemName: "xmark").font(.caption.weight(.bold))
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Dismiss")
            }
        }
        .padding(10)
        .glassEffect(.regular.tint(tint.opacity(0.15)), in: .rect(cornerRadius: 12))
    }
}
