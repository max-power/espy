import BenchCore
import SwiftUI

struct ContentView: View {
    @Environment(AppModel.self) private var model
    @State private var columns = NavigationSplitViewVisibility.all

    var body: some View {
        @Bindable var model = model
        NavigationSplitView(columnVisibility: $columns) {
            List(model.devices, selection: $model.selection) { device in
                VStack(alignment: .leading, spacing: 2) {
                    HStack {
                        Text(model.name(device)).fontWeight(.medium)
                        Spacer()
                        if model.isBusy(device) {
                            ProgressView().controlSize(.small)
                        } else if model.monitor(device)?.connected == true {
                            Image(systemName: "waveform").foregroundStyle(.green).help("Monitoring")
                        }
                    }
                    Text("\(model.record(device).firmware?.project ?? device.kind) · \(device.shortPort)")
                        .font(.caption).foregroundStyle(.secondary)
                }
                .padding(.vertical, 2)
                .tag(device.id)
            }
            .navigationSplitViewColumnWidth(min: 200, ideal: 230)
            // The standard sidebar button sits next to the window buttons; this one sits at the sidebar's right edge.
            .toolbar(removing: .sidebarToggle)
            .toolbar {
                if #available(macOS 26.0, *) {
                    ToolbarSpacer(.flexible)
                }
                ToolbarItem { sidebarButton }
            }
        } detail: {
            if let device = model.selectedDevice {
                DeviceView(device: device).id(device.id)
            } else {
                ContentUnavailableView("No board connected", systemImage: "cable.connector",
                                       description: Text("Plug in an ESP32 with a USB data cable."))
            }
        }
        .alert("ESP Bench", isPresented: Binding(
            get: { model.errorMessage != nil },
            set: { if !$0 { model.errorMessage = nil } })
        ) {
            Button("OK") {}
        } message: {
            Text(model.errorMessage ?? "")
        }
    }

    private var sidebarButton: some View {
        Button {
            withAnimation { columns = columns == .detailOnly ? .all : .detailOnly }
        } label: {
            Label(columns == .detailOnly ? "Show Sidebar" : "Hide Sidebar", systemImage: "sidebar.left")
        }
    }
}
