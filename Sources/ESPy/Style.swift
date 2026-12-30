import SwiftUI

extension View {
    /// The rounded panel every section of a board's page sits in.
    func card() -> some View {
        padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color(nsColor: .separatorColor)))
    }
}

/// A small icon-only button. The title is its tooltip and accessibility label.
struct IconButton: View {
    let title: String
    let systemImage: String
    var active = false
    /// Lights up for a moment after a press, for actions that show nothing else.
    var flashes = false
    /// Turns red under the mouse, for what deletes or erases.
    var destructive = false
    let action: () -> Void
    @State private var flashing = false
    @State private var flash: Task<Void, Never>?
    @State private var hovering = false
    @Environment(\.isEnabled) private var enabled

    var body: some View {
        let lit = active || flashing
        Button {
            action()
            if flashes { light() }
        } label: {
            Label(title, systemImage: systemImage)
                .labelStyle(.iconOnly)
                .foregroundStyle(destructive && hovering && enabled ? Color.red : lit ? Color.accentColor : Color.secondary)
                // These icons are gray to begin with, so one that cannot be pressed has to be fainter still.
                .opacity(enabled ? 1 : 0.35)
                .frame(width: 26, height: 22)
                .background(lit ? Color.accentColor.opacity(0.14) : .clear, in: RoundedRectangle(cornerRadius: 6))
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .hoverHighlight(destructive: destructive)
        .onContinuousHover { phase in
            if case .active = phase { hovering = true } else { hovering = false }
        }
        .help(title)
    }

    private func light() {
        flash?.cancel()
        flashing = true
        flash = Task {
            try? await Task.sleep(for: .milliseconds(500))
            // A second press starts the time again.
            if !Task.isCancelled { flashing = false }
        }
    }
}

/// The tint under the mouse, for buttons macOS gives no hover state of its own.
private struct HoverHighlight: ViewModifier {
    let outset: CGFloat
    let destructive: Bool
    @Environment(\.isEnabled) private var enabled
    @State private var hovering = false

    func body(content: Content) -> some View {
        let lit = hovering && enabled
        content
            .overlay {
                RoundedRectangle(cornerRadius: 6)
                    .fill(destructive ? Color.red.opacity(lit ? 0.14 : 0) : Color.primary.opacity(lit ? 0.07 : 0))
                    .padding(-outset)
                    .allowsHitTesting(false)
            }
            // Not `onHover`: with it the board's name in the title bar showed tinted as soon as the
            // window opened. This only reacts to a mouse that moves.
            .onContinuousHover { phase in
                if case .active = phase { hovering = true } else { hovering = false }
            }
    }
}

extension View {
    /// Tints a button while the mouse is over it. Goes before `.disabled`, so a disabled button stays plain.
    /// `outset` widens the tint around a bare label without moving it.
    func hoverHighlight(outset: CGFloat = 0, destructive: Bool = false) -> some View {
        modifier(HoverHighlight(outset: outset, destructive: destructive))
    }
}

/// A title bar button: the icon with its name in small letters underneath.
struct UnderIconLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        VStack(spacing: 2) {
            configuration.icon.font(.system(size: 14)).frame(height: 17)
            configuration.title.font(.system(size: 10))
        }
        .fixedSize()
        .padding(.horizontal, 3)
    }
}

/// A title bar button's border, tall enough for the icon and its name. The system's own is too low for both.
struct HeaderButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        Face(configuration: configuration)
    }

    private struct Face: View {
        let configuration: ButtonStyle.Configuration
        @Environment(\.isEnabled) private var enabled
        @State private var hovering = false

        var body: some View {
            let shape = RoundedRectangle(cornerRadius: 9)
            configuration.label
                .labelStyle(UnderIconLabelStyle())
                .padding(.horizontal, 3)
                .foregroundStyle(enabled ? Color.primary.opacity(0.75) : Color.primary.opacity(0.25))
                .frame(minWidth: 50)
                .frame(height: 40)
                .background(Color.primary.opacity(!enabled ? 0 : configuration.isPressed ? 0.12 : hovering ? 0.06 : 0),
                            in: shape)
                .overlay(shape.strokeBorder(Color(nsColor: .separatorColor)))
                .contentShape(shape)
                .onHover { hovering = $0 }
                // A little air between neighbours.
                .padding(.horizontal, 2)
        }
    }
}

extension View {
    /// Shows the up and down resize pointer while the mouse is over this.
    @ViewBuilder
    func resizePointer() -> some View {
        if #available(macOS 15.0, *) {
            pointerStyle(.rowResize)
        } else {
            onHover { inside in
                if inside { NSCursor.resizeUpDown.push() } else { NSCursor.pop() }
            }
        }
    }
}
