import SwiftUI

/// Shared layout and style for the panel, modelled on Control Center modules:
/// plain sections separated by hairlines, with Liquid Glass reserved for the
/// controls themselves (glass on glass muddies the popover's own material).
enum Panel {
    static let width: CGFloat = 320
    static let maxHeight: CGFloat = 760
    static let inset: CGFloat = 16
    static let rowCorner: CGFloat = 8
}

/// A titled panel section.
struct PanelSection<Accessory: View, Content: View>: View {
    let title: String
    @ViewBuilder var accessory: Accessory
    @ViewBuilder var content: Content

    init(_ title: String, @ViewBuilder accessory: () -> Accessory = { EmptyView() },
         @ViewBuilder content: () -> Content) {
        self.title = title
        self.accessory = accessory()
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(title).font(.subheadline.weight(.semibold))
                Spacer(minLength: 8)
                accessory
            }
            content
        }
        .padding(.horizontal, Panel.inset)
        .padding(.vertical, 12)
    }
}

/// Hairline between sections, inset like Control Center's.
struct SectionDivider: View {
    var body: some View { Divider().padding(.horizontal, Panel.inset) }
}

/// Small grey explanatory text.
struct Footnote: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// Highlights a row on hover, like menu and Control Center rows.
struct HoverHighlight: ViewModifier {
    @State private var hovering = false

    func body(content: Content) -> some View {
        content
            .contentShape(RoundedRectangle(cornerRadius: Panel.rowCorner))
            .background(
                RoundedRectangle(cornerRadius: Panel.rowCorner)
                    .fill(Color.primary.opacity(hovering ? 0.07 : 0))
            )
            .onHover { hovering = $0 }
            .animation(.easeOut(duration: 0.12), value: hovering)
    }
}

/// Fades content in when it appears, without moving it.
///
/// The popover resizes to its content in one step; animating the layout
/// (sliding rows) runs behind the window's resize, so content lags behind
/// the frame and gets clipped when shrinking. Anything that changes the
/// panel's height therefore changes instantly and only fades in.
struct FadeIn: ViewModifier {
    @State private var shown = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .opacity(shown || reduceMotion ? 1 : 0)
            .onAppear { withAnimation(.easeOut(duration: 0.18)) { shown = true } }
    }
}

extension View {
    func hoverHighlight() -> some View { modifier(HoverHighlight()) }

    /// See `FadeIn`.
    func fadeIn() -> some View { modifier(FadeIn()) }

    /// A content group on its own glass surface, for windows (not the popover,
    /// which is already glass).
    func glassCard() -> some View {
        padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassEffect(.regular, in: .rect(cornerRadius: 16))
    }
}
