// macOS puts icons that are not a rounded square onto a grey tile. A custom Finder icon is left alone,
// so bundle.sh sets one on the finished app:  swift Icon/set-icon.swift <app>
import AppKit

let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
guard let image = NSImage(contentsOf: folder.appendingPathComponent("AppIcon.icns")),
      NSWorkspace.shared.setIcon(image, forFile: CommandLine.arguments[1]) else {
    fputs("Could not set the icon.\n", stderr)
    exit(1)
}
