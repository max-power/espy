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
