import AppKit
import ESPyCore
import SwiftUI

/// The "About ESPy" menu item.
struct AboutButton: View {
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Button("About ESPy") { openWindow(id: "about") }
    }
}

struct AboutView: View {
    @Environment(AppModel.self) private var model
    @State private var clicks = 0
    @State private var log: [String] = []
    /// Bumped to boot again.
    @State private var boot = 0

    private var awake: Bool { clicks >= EasterEgg.clicksToWake }

    var body: some View {
        VStack(spacing: 8) {
            // A button, so that VoiceOver and the keyboard can press it too. Nothing gives it away.
            Button {
                if awake { boot += 1 } else { clicks += 1 }
            } label: {
                ChipFace(awake: awake)
                    .frame(width: 112, height: 112)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .focusEffectDisabled()
            .accessibilityLabel("ESPy icon")
            .padding(.bottom, 6)
            Text("ESPy").font(.title.bold())
            Text("Version \(version)").font(.caption).foregroundStyle(.secondary)
            Text("Keeps an eye on your ESP32 boards.").font(.callout).foregroundStyle(.secondary)
            if awake { serial }
        }
        .padding(.horizontal, 24)
        .padding(.bottom, 24)
        .padding(.top, 8)
        .frame(width: awake ? 440 : 300)
        .task(id: awake ? boot + 1 : 0) {
            guard awake else { return }
            log = []
            let boards = model.devices.map(model.name)
            for line in EasterEgg.bootLog(boards: boards) {
                try? await Task.sleep(for: .milliseconds(450))
                if Task.isCancelled { return }
                log.append(line)
            }
        }
        // The next visitor finds it asleep again. SwiftUI keeps a closed window's state, so this has
        // to listen for the close itself.
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.willCloseNotification)) { note in
            guard (note.object as? NSWindow)?.title == "About ESPy" else { return }
            clicks = 0
            log = []
        }
    }

    private var serial: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(Array(log.enumerated()), id: \.offset) { _, line in
                Text(line)
                    .foregroundStyle(line.hasPrefix("E") ? .red : line.hasPrefix("W") ? .yellow : .green)
            }
        }
        .font(.system(size: 10, design: .monospaced))
        .textSelection(.enabled)
        .frame(maxWidth: .infinity, minHeight: 150, alignment: .topLeading)
        .padding(10)
        .background(.black.opacity(0.85), in: RoundedRectangle(cornerRadius: 8))
        .padding(.top, 8)
    }

    private var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
    }
}

/// The app icon. Once awake, the chip has eyes that follow the pointer and blink.
private struct ChipFace: View {
    let awake: Bool
    @State private var anchor = NSView()

    /// The icon file itself: the system's copy may sit on a grey tile.
    private static let icon = Bundle.main.url(forResource: "AppIcon", withExtension: "icns")
        .flatMap(NSImage.init(contentsOf:)) ?? NSApplication.shared.applicationIconImage!

    var body: some View {
        GeometryReader { proxy in
            let side = min(proxy.size.width, proxy.size.height)
            ZStack {
                Image(nsImage: Self.icon).resizable()
                if awake {
                    // Covers the bolt: the chip's body, placed as in Icon/make-icon.swift.
                    RoundedRectangle(cornerRadius: side * 68 / 572)
                        .fill(LinearGradient(colors: [Color(red: 0.17, green: 0.20, blue: 0.31),
                                                      Color(red: 0.07, green: 0.08, blue: 0.16)],
                                             startPoint: .top, endPoint: .bottom))
                        .frame(width: side * 460 / 572, height: side * 460 / 572)
                    eyes(side: side)
                }
            }
            .frame(width: side, height: side)
        }
        .background(Anchor(view: anchor))
        .animation(.easeOut(duration: 0.2), value: awake)
    }

    private func eyes(side: CGFloat) -> some View {
        TimelineView(.periodic(from: .now, by: 1.0 / 30)) { context in
            let look = lookAtPointer(reach: side * 0.05)
            let blinking = context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 3.7) < 0.13
            HStack(spacing: side * 0.08) {
                ForEach(0..<2, id: \.self) { _ in
                    ZStack {
                        Circle().fill(.white)
                        Circle().fill(.black)
                            .frame(width: side * 0.12, height: side * 0.12)
                            .offset(x: look.width, y: look.height)
                    }
                    .frame(width: side * 0.25, height: side * 0.25)
                    .scaleEffect(y: blinking ? 0.08 : 1)
                }
            }
        }
    }

    /// Towards the pointer, wherever on the screen it is.
    private func lookAtPointer(reach: CGFloat) -> CGSize {
        guard let window = anchor.window else { return .zero }
        let centre = window.convertPoint(toScreen: anchor.convert(
            NSPoint(x: anchor.bounds.midX, y: anchor.bounds.midY), to: nil))
        let pointer = NSEvent.mouseLocation
        // The screen counts upwards, the view downwards.
        let look = EasterEgg.gaze(dx: pointer.x - centre.x, dy: centre.y - pointer.y, reach: reach)
        return CGSize(width: look.x, height: look.y)
    }

    /// An empty AppKit view, to find out where on the screen the chip is.
    private struct Anchor: NSViewRepresentable {
        let view: NSView
        func makeNSView(context: Context) -> NSView { view }
        func updateNSView(_ nsView: NSView, context: Context) {}
    }
}
