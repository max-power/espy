import AppKit
import SwiftUI

/// The colour of the circuit board on the icon, chosen in the About window.
enum BoardColor: String, CaseIterable {
    case green, yellow, red, blue, black, white

    static let key = "boardColor"

    static var chosen: BoardColor {
        BoardColor(rawValue: UserDefaults.standard.string(forKey: key) ?? "") ?? .green
    }

    var swatch: Color {
        switch self {
        case .green: Color(red: 0.14, green: 0.52, blue: 0.35)
        case .yellow: Color(red: 0.93, green: 0.72, blue: 0.07)
        case .red: Color(red: 0.75, green: 0.22, blue: 0.18)
        case .blue: Color(red: 0.16, green: 0.44, blue: 0.75)
        case .black: Color(red: 0.16, green: 0.18, blue: 0.20)
        case .white: .white
        }
    }

    /// The icon with this board, as Icon/make-icon.swift draws it.
    var icon: NSImage {
        let url = self == .green
            ? Bundle.main.url(forResource: "AppIcon", withExtension: "icns")
            : Bundle.main.url(forResource: "AppIcon-\(rawValue)", withExtension: "png")
        return url.flatMap(NSImage.init(contentsOf:)) ?? NSApplication.shared.applicationIconImage
    }

    /// Changes the Dock icon while the app runs. Green gives the Dock back the app's own icon.
    @MainActor
    func showInDock() {
        NSApplication.shared.applicationIconImage = self == .green ? nil : icon
    }
}
