import ESPyCore
import SwiftUI

/// The board itself: its picture and what is known about it.
struct BoardCard: View {
    /// The picture is hidden for now.
    static let showsPicture = false

    @Environment(AppModel.self) private var model
    let device: Device
    @AppStorage("baud") private var baud = 460_800
    @State private var choosing = false

    private var record: BoardRecord { model.record(device) }

    var body: some View {
        if device.isRaspberryPi { notESP32 } else { card }
    }

    private var notESP32: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "cpu").font(.title3).foregroundStyle(.secondary)
                Text(device.kind).font(.headline)
                Spacer()
            }
            Divider()
            Text("Not an ESP32, so ESPY cannot identify, flash or back it up. The serial monitor works.")
                .font(.callout)
        }
        .card()
    }

    private var card: some View {
        HStack(alignment: .top, spacing: 18) {
            if Self.showsPicture {
                Button { choosing = true } label: { picture }
                    .buttonStyle(.plain)
                    .help("Change the picture")
                    .popover(isPresented: $choosing, arrowEdge: .bottom) { chooser }
            }
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Image(systemName: "cpu").font(.title3).foregroundStyle(.secondary)
                    Text(record.hardware?.chip ?? device.kind).font(.headline)
                    if let revision = record.hardware?.revision {
                        Text("rev \(revision)").font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button { model.identify(device, baud: baud) } label: {
                        Label("Identify", systemImage: "cpu")
                    }
                    .hoverHighlight()
                    .help("Read the chip and firmware from the board. Restarts it.")
                    .disabled(model.isBusy(device))
                }
                Divider()
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 130), alignment: .topLeading)],
                          alignment: .leading, spacing: 10) {
                    ForEach(facts, id: \.label) { fact in
                        VStack(alignment: .leading, spacing: 1) {
                            Text(fact.label).font(.caption).foregroundStyle(.secondary)
                            Text(fact.value).font(.callout).lineLimit(1).textSelection(.enabled)
                        }
                        .help(fact.help)
                    }
                }
                if record.hardware?.chip == nil {
                    Text("Identify reads the chip from the board.")
                        .font(.caption).foregroundStyle(.tertiary)
                }
            }
        }
        .card()
    }

    private struct Fact {
        let label: String
        let value: String
        var help = ""
    }

    private var facts: [Fact] {
        var facts = [firmware]
        if let found = record.firmware {
            facts.append(Fact(label: "Built", value: found.built, help: found.built))
            facts.append(Fact(label: "ESP-IDF", value: found.idfVersion))
        }
        let hardware = record.hardware
        // The header shows the MAC of a board on its own USB; an adapter's board needs it here.
        if device.mac == nil, let mac = hardware?.mac { facts.append(Fact(label: "MAC", value: mac)) }
        let optional = [("Flash", hardware?.flash), ("PSRAM", hardware?.psram), ("Clock", hardware?.clock),
                        ("Cores", hardware?.cores), ("Wireless", hardware?.wireless)]
        facts += optional.compactMap { label, value in value.map { Fact(label: label, value: $0, help: $0) } }
        if let flashed = record.lastFlashed {
            facts.append(Fact(label: "Last flashed", value: flashed.formatted(date: .abbreviated, time: .shortened)))
        }
        return facts
    }

    private var firmware: Fact {
        if let erased = record.erased {
            return Fact(label: "Firmware", value: "None, erased",
                        help: "Erased " + erased.formatted(date: .abbreviated, time: .shortened))
        }
        guard let found = record.firmware, let seen = record.firmwareSeen else {
            return Fact(label: "Firmware", value: "Not read yet")
        }
        return Fact(label: "Firmware", value: "\(found.project) \(found.version)",
                    help: "\(found.project) \(found.version), seen " + seen.formatted(date: .abbreviated, time: .shortened))
    }

    @ViewBuilder
    private var picture: some View {
        if let photo = model.photo(device) {
            Image(nsImage: photo)
                .resizable().scaledToFit()
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .frame(width: BoardDrawing.size.width, height: BoardDrawing.size.height)
                .contentShape(Rectangle())
        } else {
            drawing(record.shape ?? .devKit).contentShape(Rectangle())
        }
    }

    private func drawing(_ shape: BoardShape) -> BoardDrawing {
        BoardDrawing(shape: shape,
                     screen: record.erased == nil ? record.firmware?.project ?? "ESPY" : "",
                     chip: record.hardware?.chip ?? "ESP32")
    }

    private var chooser: some View {
        VStack(spacing: 12) {
            HStack(spacing: 8) {
                ForEach(BoardShape.allCases, id: \.self) { shape in
                    let selected = model.photo(device) == nil && (record.shape ?? .devKit) == shape
                    Button { model.setShape(shape, for: device) } label: {
                        VStack(spacing: 4) {
                            drawing(shape)
                                .scaleEffect(0.6)
                                .frame(width: BoardDrawing.size.width * 0.6, height: BoardDrawing.size.height * 0.6)
                            Text(shape.title).font(.caption)
                        }
                        .padding(8)
                        .background(selected ? Color.accentColor.opacity(0.14) : .clear,
                                    in: RoundedRectangle(cornerRadius: 8))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            HStack {
                Button("Choose Photo…") {
                    choosing = false
                    model.choosePhoto(for: device)
                }
                if model.photo(device) != nil {
                    Button("Remove Photo") { model.removePhoto(for: device) }
                }
            }
            Text("Or drop a picture on the window.").font(.caption).foregroundStyle(.secondary)
        }
        .padding(14)
    }
}
