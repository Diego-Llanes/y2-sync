import SwiftUI

struct Sidebar: View {
    @Bindable var model: AppModel

    var body: some View {
        List(selection: Binding<Page?>(get: { model.page }, set: { if let p = $0 { model.go(p) } })) {
            Section("Library") {
                ForEach(Page.library, id: \.self) { p in Label(p.title, systemImage: p.symbol) }
            }
            Section("Add to Y2") {
                Label(Page.add.title, systemImage: Page.add.symbol).badge(model.chosen.count).tag(Page.add)
            }
            let tidy = Page.tidy.filter { badge($0) > 0 || $0 == model.page }
            if !tidy.isEmpty {
                Section("Tidy Up") {
                    ForEach(tidy, id: \.self) { p in Label(p.title, systemImage: p.symbol).badge(badge(p)) }
                }
            }
        }
        .listStyle(.sidebar)
        .safeAreaInset(edge: .bottom, spacing: 0) { DeviceFooter(device: model.device, reading: model.scanningLibrary) }
    }

    func badge(_ p: Page) -> Int {
        p == .fixes ? model.library.reduce(0) { $0 + $1.pendingCount } : model.tidy(p).count
    }
}

/// The player and its space, at the foot of the sidebar.
struct DeviceFooter: View {
    let device: Device
    let reading: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Divider()
            HStack(spacing: 10) {
                Image(systemName: "ipod").font(.title2).foregroundStyle(.secondary).frame(width: 22)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Y2").font(.headline)
                    Text(line).font(.caption).foregroundStyle(.secondary).lineLimit(3).help(line)
                }
                Spacer(minLength: 0)
                if busy { ProgressView().controlSize(.small) }
            }
            .padding(.horizontal, 16).padding(.top, 4)
            if device.state == .ready, device.totalBytes > 0 {
                ProgressView(value: Double(device.totalBytes - device.freeBytes), total: Double(device.totalBytes))
                    .controlSize(.small).padding(.horizontal, 16)
                    .accessibilityLabel("Space used on the Y2")
            }
            if case .error = device.state {
                Button("Try Again") { device.connect() }.controlSize(.small).padding(.leading, 48)
            }
        }
        .padding(.bottom, 14)
    }

    var busy: Bool { reading || device.state == .connecting || device.state == .plugged }
    var line: String {
        switch device.state {
        case .absent: "Not connected"
        case .plugged, .connecting: "Connecting…"
        case .ready: "\(fmt(device.freeBytes)) free"
        case .error(let m): m
        }
    }
}
