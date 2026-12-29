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
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .labelStyle(.iconOnly)
                .foregroundStyle(active ? Color.accentColor : Color.secondary)
                .frame(width: 26, height: 22)
                .background(active ? Color.accentColor.opacity(0.14) : .clear, in: RoundedRectangle(cornerRadius: 6))
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .help(title)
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
