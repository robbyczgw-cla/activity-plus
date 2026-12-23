import ActivityCore
import SwiftUI

/// The compact view shown when clicking the menu bar item.
struct MenuBarPanel: View {
    @Environment(Monitor.self) private var monitor
    @Environment(AppServices.self) private var services
    @Environment(\.colorScheme) private var colorScheme
    @AppStorage("menuBarPanelTab") private var tab: Tab = .overview
    @AppStorage("hiddenPanelTabs") private var hiddenTabs = ""
    @AppStorage("panelBusyCount") private var busyCount = 5
    @AppStorage("panelTheme") private var themeRaw = PanelTheme.system.rawValue
    @AppStorage("accentColor") private var accent = "system"
    private var theme: PanelTheme { PanelTheme(rawValue: themeRaw) ?? .system }
    /// The tab to show when opened from a specific menu bar item.
    var initialTab: Tab?
    var close: (() -> Void)?

    private var visibleTabs: [Tab] {
        let hidden = Set(hiddenTabs.split(separator: ",").map(String.init))
        let tabs = Tab.allCases.filter { !hidden.contains($0.rawValue) }
        return tabs.isEmpty ? [.overview] : tabs
    }

    enum Tab: String, CaseIterable, Identifiable {
        case overview, cpu, memory, gpu, disk, network, battery, projects
        var id: String { rawValue }
        var metric: Metric? {
            switch self {
            case .cpu: .cpu
            case .memory: .memory
            case .gpu: .gpu
            case .disk: .disk
            case .network: .network
            case .battery: .energy
            case .overview, .projects: nil
            }
        }
        var title: String {
            switch self {
            case .overview: String(localized: "Overview")
            case .battery: String(localized: "Battery")
            case .projects: String(localized: "Projects")
            default: metric?.title ?? ""
            }
        }
        var systemImage: String {
            switch self {
            case .overview: "square.grid.2x2"
            case .battery: "battery.75percent"
            case .projects: "hammer"
            default: metric?.systemImage ?? "circle"
            }
        }
        /// The main window page with the same content.
        var page: String {
            switch self {
            case .overview: "overview"
            case .battery: "battery"
            case .projects: "projects"
            default: "metric:\(metric!.rawValue)"
            }
        }
    }

    var body: some View {
        let s = monitor.snapshot
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(tab.title).font(.headline)
                Spacer()
                Text("Up \(Format.duration(s.uptime))").font(.caption).foregroundStyle(.secondary)
            }
            Picker("", selection: $tab) {
                ForEach(visibleTabs) { Image(systemName: $0.systemImage).tag($0).help($0.title) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            switch tab {
            case .overview: overview
            case .battery: battery
            case .projects: projects
            default: if let metric = tab.metric { detail(for: metric) }
            }

            if tab != .projects && busyCount > 0 {
                Divider()
                Text(tab == .battery ? "Using the most energy" : "Busiest right now")
                    .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                let metric = tab.metric ?? .cpu
                ForEach(s.apps.sorted { metric.value($0) > metric.value($1) }.prefix(busyCount)) { app in
                    BusyRow(app: app, metric: metric)
                }
            }

            Divider()
            HStack {
                Button("Open Activity+") {
                    // Opens on the tab you were looking at here.
                    close?()
                    WindowOpener.openMain(page: tab.page)
                }
                .keyboardShortcut("o")
                Spacer()
                Button {
                    close?()
                    WindowOpener.openSettings()
                } label: { Image(systemName: "gearshape") }
                .buttonStyle(.borderless)
                .help("Settings")
                Button("Quit") { NSApp.terminate(nil) }.keyboardShortcut("q")
            }
        }
        .padding(14)
        .frame(width: 360)
        .background(theme.background(accent: AccentChoice.color(accent)))
        .environment(\.colorScheme, theme.colorScheme ?? colorScheme)
        .tint(AccentChoice.color(accent))
        .onAppear {
            monitor.panelVisible = true
            if let initialTab, visibleTabs.contains(initialTab) { tab = initialTab }
            if !visibleTabs.contains(tab) { tab = visibleTabs[0] }
        }
        .onDisappear { monitor.panelVisible = false }
    }

    // MARK: Tabs

    private var overview: some View {
        let tiles = PanelTile.load()
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: 10) {
            ForEach(tiles) { tile in
                tileView(tile)
            }
        }
    }

    private func tileView(_ tile: PanelTile) -> some View {
        Button {
            if let target = tile.tab, visibleTabs.contains(target) { tab = target }
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(tile.title).font(.caption).foregroundStyle(tile.tint).lineLimit(1)
                BigNumber(text: tile.value(monitor, services), size: 17)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(8)
            .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder private var battery: some View {
        let s = monitor.snapshot
        VStack(alignment: .leading, spacing: 6) {
            if let b = s.battery {
                HStack(alignment: .firstTextBaseline) {
                    BigNumber(text: Format.percent(b.percent), size: 26)
                    Spacer()
                    Text(BatteryView.stateText(b)).font(.caption).foregroundStyle(.secondary)
                }
                UsageBar(fraction: b.percent / 100, tint: b.percent < 20 ? .red : .green)
                if b.isCharging {
                    StatLine(label: "Charging at", value: Format.watts(abs(b.batteryPower))
                             + (b.chargeRate.map { String(format: " · %+.0f %%/h", locale: Format.locale, $0) } ?? ""))
                    if let t = b.timeToFull, t > 0 { StatLine(label: "Full in", value: Format.duration(t)) }
                } else if b.isPluggedIn {
                    StatLine(label: "Battery", value: b.hold?.summary ?? String(localized: "Resting, the adapter powers the Mac"))
                } else {
                    StatLine(label: "Remaining", value: b.timeRemaining.map(Format.duration) ?? String(localized: "Calculating…"))
                }
                StatLine(label: "Mac power draw", value: b.systemPower.map(Format.watts) ?? "–")
                if b.isPluggedIn, let input = b.adapterInputPower {
                    StatLine(label: "Adapter", value: Format.watts(input) + (b.adapterWatts.map { " of \($0) W" } ?? ""))
                }
                StatLine(label: "Health", value: (b.health.map { Format.percent($0) } ?? "–")
                         + (b.designCycleCount.map { _ in " · \(b.cycleCount) cycles" } ?? ""))
            } else {
                StatLine(label: "Apps power", value: Format.watts(s.apps.reduce(0) { $0 + $1.powerWatts }))
            }
            ForEach(services.accessories) { device in
                StatLine(label: device.name, value: device.levels.map { ($0.label.map { $0 + " " } ?? "") + "\($0.percent) %" }.joined(separator: " · "))
            }
        }
    }

    @ViewBuilder private var projects: some View {
        let servers = services.projects.projects.flatMap { project in project.servers.map { (project.name, $0) } }
        VStack(alignment: .leading, spacing: 8) {
            if servers.isEmpty {
                Text("No dev servers running.").foregroundStyle(.secondary).font(.callout)
            }
            ForEach(servers.prefix(8), id: \.1.id) { project, server in
                HStack(spacing: 8) {
                    Text(server.ports.first.map(String.init) ?? "–")
                        .font(.system(.caption, design: .monospaced).weight(.semibold))
                        .padding(.horizontal, 5).padding(.vertical, 1)
                        .background(Color.accentColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 4))
                        .frame(width: 54, alignment: .leading)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(project).font(.callout).lineLimit(1)
                        Text(server.isIdle() ? "idle · \(Format.memory(server.memory))" : "working · \(Format.memory(server.memory))")
                            .font(.caption2).foregroundStyle(server.isIdle() ? .orange : .secondary)
                    }
                    Spacer()
                    Button("Stop…") { stop(server, project: project) }.controlSize(.small)
                }
            }
        }
    }

    // MARK: Pieces

    private func stop(_ server: DevServer, project: String) {
        let ports = server.ports.map(String.init).joined(separator: ", ")
        guard Confirm.ask(String(localized: "Stop \(project) on port \(ports)?"),
                          String(localized: "\(server.command) will be asked to stop. \(Format.memory(server.memory)) and the port will be freed."),
                          button: String(localized: "Stop")) else { return }
        ProjectScanner.stop(server)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { services.scanProjects() }
    }

    @ViewBuilder private func detail(for metric: Metric) -> some View {
        let s = monitor.snapshot
        let h = monitor.history
        VStack(alignment: .leading, spacing: 6) {
            switch metric {
            case .cpu:
                BigNumber(text: Format.percent(s.cpu.total), size: 26)
                Sparkline(values: h.cpu.values, tint: metric.tint, maxValue: 100).frame(height: 44)
                StatLine(label: "User", value: Format.percent(s.cpu.user))
                StatLine(label: "System", value: Format.percent(s.cpu.system))
                if let t = s.sensors.cpuTemperature { StatLine(label: "Temperature", value: Format.temperature(t)) }
            case .memory:
                HStack { BigNumber(text: Format.memory(s.memory.used), size: 26); Spacer(); PressureBadge(pressure: s.memory.pressure) }
                MemoryBar(stats: s.memory)
                StatLine(label: "Compressed", value: Format.memory(s.memory.compressed))
                StatLine(label: "Swap", value: Format.memory(s.memory.swapUsed))
            case .gpu:
                BigNumber(text: Format.percent(s.gpu?.utilization ?? 0), size: 26)
                Sparkline(values: h.gpu.values, tint: metric.tint, maxValue: 100).frame(height: 44)
                if let t = s.sensors.gpuTemperature { StatLine(label: "Temperature", value: Format.temperature(t)) }
            case .disk:
                BigNumber(text: Format.storage(s.disk.free) + String(localized: " free"), size: 22)
                StatLine(label: "Reading", value: Format.rate(s.disk.readRate))
                StatLine(label: "Writing", value: Format.rate(s.disk.writeRate))
                StatLine(label: "Written today", value: Format.storage(UInt64(services.today.diskWritten)))
            case .network:
                BigNumber(text: Format.networkRate(s.network.inRate), size: 26)
                Sparkline(values: h.netIn.values, tint: metric.tint).frame(height: 44)
                StatLine(label: "Uploading", value: Format.networkRate(s.network.outRate))
                StatLine(label: "Today", value: Format.storage(UInt64(services.today.received + services.today.sent)))
            case .energy:
                EmptyView()
            }
        }
    }
}

/// One of the busiest apps, with a quit button on hover. Quitting always asks first.
private struct BusyRow: View {
    let app: AppGroup
    let metric: Metric
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 8) {
            AppIconView(app: app, size: 18)
            Text(app.name).lineLimit(1)
            Spacer()
            if hovering && app.kind != .system {
                Button { quit() } label: { Image(systemName: "xmark.circle.fill") }
                    .buttonStyle(.borderless)
                    .foregroundStyle(.secondary)
                    .help(String(localized: "Quit \(app.name)…"))
            }
            Text(metric.format(metric.value(app))).monospacedDigit().foregroundStyle(.secondary)
        }
        .font(.callout)
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .contextMenu {
            Button("Quit \(app.name)…") { quit() }.disabled(app.kind == .system)
            Button("Force Quit \(app.name)…") { quit(force: true) }.disabled(app.kind == .system)
        }
    }

    private func quit(force: Bool = false) {
        let count = app.processes.count
        guard Confirm.ask(force ? String(localized: "Force quit \(app.name)?") : String(localized: "Quit \(app.name)?"),
                          String(localized: "\(count) processes will close.")
                            + (force ? String(localized: " Unsaved changes will be lost.") : ""),
                          button: force ? String(localized: "Force Quit") : String(localized: "Quit")) else { return }
        if case .denied(let message) = ProcessActions.quit(app, force: force) {
            _ = Confirm.ask(String(localized: "Could not quit"), message, button: "OK", cancel: false)
        }
    }
}

/// A modal confirmation that works from the menu bar panel (SwiftUI dialogs there can close the panel first).
@MainActor
enum Confirm {
    static func ask(_ title: String, _ message: String, button: String, cancel: Bool = true) -> Bool {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.alertStyle = cancel ? .warning : .informational
        alert.addButton(withTitle: button)
        if cancel { alert.addButton(withTitle: String(localized: "Cancel")) }
        NSApp.activate()
        return alert.runModal() == .alertFirstButtonReturn
    }
}
