import AppKit
import ESPyCore
import SwiftUI

/// The "About ESPY" menu item.
struct AboutButton: View {
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Button("About ESPY") { openWindow(id: "about") }
    }
}

struct AboutView: View {
    @Environment(AppModel.self) private var model
    @AppStorage(BoardColor.key) private var boardColor = BoardColor.green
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
                ChipFace(awake: awake, board: boardColor)
                    .frame(width: 144, height: 144)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .focusEffectDisabled()
            .accessibilityLabel("ESPY icon")
            .padding(.bottom, 6)
            Text("ESPY").font(.title.bold())
            Text("Version \(version)").font(.caption).foregroundStyle(.secondary)
            Text("Keeps an eye on your ESP32 boards.").font(.callout).foregroundStyle(.secondary)
            swatches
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
            guard (note.object as? NSWindow)?.title == "About ESPY" else { return }
            clicks = 0
            log = []
        }
    }

    private var swatches: some View {
        HStack(spacing: 10) {
            ForEach(BoardColor.allCases, id: \.self) { color in
                Button {
                    boardColor = color
                    color.showInDock()
                } label: {
                    Circle().fill(color.swatch)
                        .overlay(Circle().strokeBorder(Color.primary.opacity(0.18)))
                        .frame(width: 16, height: 16)
                        .padding(3)
                        .overlay(Circle().strokeBorder(boardColor == color ? Color.accentColor : .clear, lineWidth: 2))
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .help("\(color.rawValue.capitalized) circuit board")
                .accessibilityLabel("\(color.rawValue.capitalized) circuit board")
                .accessibilityAddTraits(boardColor == color ? .isSelected : [])
            }
        }
        .padding(.top, 6)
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
    let board: BoardColor
    @State private var anchor = NSView()

    var body: some View {
        GeometryReader { proxy in
            let side = min(proxy.size.width, proxy.size.height)
            // The chip's body on the icon, as in Icon/make-icon.swift.
            let body = side * 460 * 0.98 / 1024
            ZStack {
                Image(nsImage: board.icon).resizable()
                if awake {
                    // Covers the bolt.
                    Squircle()
                        .fill(LinearGradient(colors: [Color(red: 0.17, green: 0.20, blue: 0.31),
                                                      Color(red: 0.07, green: 0.08, blue: 0.16)],
                                             startPoint: .top, endPoint: .bottom))
                        .overlay(Squircle().stroke(.white.opacity(0.14), lineWidth: side * 4 / 1024))
                        .frame(width: body, height: body)
                    eyes(chip: body)
                }
            }
            .frame(width: side, height: side)
        }
        .background(Anchor(view: anchor))
        .animation(.easeOut(duration: 0.2), value: awake)
    }

    private func eyes(chip: CGFloat) -> some View {
        TimelineView(.periodic(from: .now, by: 1.0 / 30)) { context in
            let look = lookAtPointer(reach: chip * 0.062)
            let blinking = context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 3.7) < 0.13
            HStack(spacing: chip * 0.1) {
                ForEach(0..<2, id: \.self) { _ in
                    ZStack {
                        Circle().fill(.white)
                        Circle().fill(.black)
                            .frame(width: chip * 0.15, height: chip * 0.15)
                            .offset(x: look.width, y: look.height)
                    }
                    .frame(width: chip * 0.31, height: chip * 0.31)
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

/// The chip's shape on the icon, as `squircle` draws it in Icon/make-icon.swift.
private struct Squircle: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        for step in 0..<360 {
            let angle = CGFloat(step) / 360 * 2 * .pi
            let (c, s) = (cos(angle), sin(angle))
            let point = CGPoint(x: rect.midX + rect.width / 2 * copysign(pow(abs(c), 0.4), c),
                                y: rect.midY + rect.height / 2 * copysign(pow(abs(s), 0.4), s))
            if step == 0 { path.move(to: point) } else { path.addLine(to: point) }
        }
        path.closeSubpath()
        return path
    }
}
