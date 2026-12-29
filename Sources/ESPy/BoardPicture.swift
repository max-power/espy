import ESPyCore
import SwiftUI

/// A drawing of a kind of board. The screen or module shows what is known about this one.
struct BoardDrawing: View {
    let shape: BoardShape
    var screen = "ESPy"
    var chip = "ESP32"

    static let size = CGSize(width: 120, height: 132)

    private let board = LinearGradient(colors: [Color(white: 0.24), Color(white: 0.10)],
                                       startPoint: .topLeading, endPoint: .bottomTrailing)
    private let metal = LinearGradient(colors: [Color(white: 0.90), Color(white: 0.62)],
                                       startPoint: .topLeading, endPoint: .bottomTrailing)
    private let gold = Color(red: 0.86, green: 0.70, blue: 0.33)

    var body: some View {
        Group {
            switch shape {
            case .devKit: devKit
            case .display: display
            case .round: round
            }
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .accessibilityLabel(shape.title)
    }

    private var devKit: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 7).fill(board).frame(width: 74, height: 128)
            HStack(spacing: 56) { pins; pins }
            VStack(spacing: 0) {
                // The antenna.
                Image(systemName: "alternatingcurrent").font(.system(size: 13, weight: .bold))
                    .foregroundStyle(gold).frame(width: 46, height: 14)
                RoundedRectangle(cornerRadius: 3).fill(metal).frame(width: 48, height: 52)
                    .overlay {
                        Text(chip).font(.system(size: 8, weight: .semibold, design: .monospaced))
                            .foregroundStyle(Color(white: 0.2)).minimumScaleFactor(0.6).lineLimit(1).padding(3)
                    }
                Spacer()
                HStack(spacing: 20) { key; key }
                usb.padding(.top, 8)
            }
            .frame(height: 128)
            .padding(.top, 4)
        }
    }

    private var display: some View {
        VStack(spacing: 0) {
            ZStack {
                RoundedRectangle(cornerRadius: 11).fill(board)
                VStack(spacing: 7) {
                    glass(RoundedRectangle(cornerRadius: 4)).frame(width: 100, height: 64)
                    HStack(spacing: 44) { key; key }
                }
            }
            .frame(width: 116, height: 96)
            usb
        }
    }

    private var round: some View {
        VStack(spacing: -3) {
            ZStack {
                // Side buttons.
                VStack(spacing: 24) { sideKey; sideKey }.offset(x: 57)
                Circle().fill(metal).frame(width: 114, height: 114)
                Circle().fill(board).frame(width: 106, height: 106)
                glass(Circle()).frame(width: 90, height: 90)
            }
            usb
        }
    }

    private func glass(_ outline: some Shape) -> some View {
        outline.fill(Color.black)
            .overlay {
                Text(screen).font(.system(size: 11, weight: .medium, design: .monospaced))
                    .foregroundStyle(Color(red: 0.35, green: 0.90, blue: 0.55))
                    .multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.6).padding(7)
            }
    }

    private var pins: some View {
        VStack(spacing: 4) {
            ForEach(0..<13, id: \.self) { _ in Circle().fill(gold).frame(width: 4.5, height: 4.5) }
        }
    }

    private var key: some View {
        Circle().fill(metal).frame(width: 9, height: 9)
    }

    private var sideKey: some View {
        RoundedRectangle(cornerRadius: 2).fill(metal).frame(width: 6, height: 16)
    }

    private var usb: some View {
        RoundedRectangle(cornerRadius: 3).fill(metal).frame(width: 24, height: 10)
    }
}
