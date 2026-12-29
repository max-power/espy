import ESPyCore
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
            // The header is set up here, so that it is the same with and without a board.
            Group {
                if let device = model.selectedDevice {
                    DeviceView(device: device).id(device.id)
                } else {
                    ContentUnavailableView("No board connected", systemImage: "cable.connector",
                                           description: Text("Plug in an ESP32 with a USB data cable."))
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .overlay { headerBackground }
            // The toolbar's own background starts a few points left of the sidebar divider.
            .toolbarBackground(.hidden, for: .windowToolbar)
        }
        .alert("ESPy", isPresented: Binding(
            get: { model.errorMessage != nil },
            set: { if !$0 { model.errorMessage = nil } })
        ) {
            Button("OK") {}
        } message: {
            Text(model.errorMessage ?? "")
        }
    }

    /// An opaque strip behind the title bar, so that the page does not show through it when scrolled.
    /// It is as wide as the detail column, so it lines up with the sidebar divider.
    private var headerBackground: some View {
        GeometryReader { proxy in
            Color(nsColor: .windowBackgroundColor)
                .frame(height: proxy.safeAreaInsets.top)
                .overlay(alignment: .bottom) { Divider() }
                .offset(y: -proxy.safeAreaInsets.top)
        }
        .allowsHitTesting(false)
    }

    private var sidebarButton: some View {
        Button {
            withAnimation { columns = columns == .detailOnly ? .all : .detailOnly }
        } label: {
            Label(columns == .detailOnly ? "Show Sidebar" : "Hide Sidebar", systemImage: "sidebar.left")
        }
    }
}
