import ActivityCore
import SwiftUI

enum SidebarItem: Hashable {
    case overview
    case metric(Metric)
    case battery, sensors
    case projects, history, alerts, sound, weekly, automations, sleep, connections, sessions
    case diagnosis, startup, storage
    case otherMacs

    struct Page {
        let item: SidebarItem
        let key: String
        let title: String
        let icon: String
        let section: String

        var localizedTitle: String { Bundle.main.localizedString(forKey: title, value: title, table: nil) }
    }

    /// Pages that share one sidebar row and switch with tabs at the top. The first visible one stands for the group,
    /// so on a Mac without a battery "Sleep" still has its own row.
    static let groups: [[SidebarItem]] = [[.history, .sessions, .weekly], [.alerts, .automations], [.battery, .sleep]]

    var group: [SidebarItem] { Self.groups.first { $0.contains(self) } ?? [self] }

    /// The rows of the sidebar: visible pages, one per group.
    static func sidebarPages(hidden: String, hasBattery: Bool) -> [Page] {
        let shown = visible(hidden: hidden, hasBattery: hasBattery)
        return shown.filter { page in page.item.group.first { item in shown.contains { $0.item == item } } == page.item }
    }

    static func visible(hidden: String, hasBattery: Bool) -> [Page] {
        let hidden = Set(hidden.split(separator: ",").map(String.init))
        return pages.filter { !hidden.contains($0.key) && ($0.item != .battery || hasBattery) }
    }

    /// Every page in sidebar order. The sidebar, Settings → Window and saved selections all come from this list.
    static let pages: [Page] = [
        Page(item: .overview, key: "overview", title: "Overview", icon: "square.grid.2x2", section: ""),
    ] + [Metric.cpu, .memory, .gpu, .disk].map(metricPage) + [
        // Right under Disk: Disk is speed and drive health, Storage is what takes the space.
        Page(item: .storage, key: "storage", title: "Storage", icon: "chart.pie", section: String(localized: "Resources")),
    ] + [Metric.network, .energy].map(metricPage) + [
        Page(item: .battery, key: "battery", title: "Battery", icon: "battery.75percent", section: String(localized: "Resources")),
        Page(item: .sensors, key: "sensors", title: "Temperatures", icon: "thermometer.medium", section: String(localized: "Resources")),
        Page(item: .projects, key: "projects", title: "Projects", icon: "hammer", section: String(localized: "Tools")),
        Page(item: .connections, key: "connections", title: "Connections", icon: "point.3.connected.trianglepath.dotted", section: String(localized: "Tools")),
        Page(item: .otherMacs, key: "otherMacs", title: "Other Macs", icon: "desktopcomputer", section: String(localized: "Tools")),
        Page(item: .history, key: "history", title: "History", icon: "clock.arrow.circlepath", section: String(localized: "Tools")),
        Page(item: .sessions, key: "sessions", title: "Sessions", icon: "record.circle", section: String(localized: "Tools")),
        Page(item: .weekly, key: "weekly", title: "Weekly Report", icon: "calendar", section: String(localized: "Tools")),
        Page(item: .alerts, key: "alerts", title: "Alerts", icon: "bell", section: String(localized: "Tools")),
        Page(item: .automations, key: "automations", title: "Automations", icon: "wand.and.stars", section: String(localized: "Tools")),
        Page(item: .sound, key: "sound", title: "Sound", icon: "speaker.wave.2", section: String(localized: "Tools")),
        Page(item: .diagnosis, key: "diagnosis", title: "Why Is It Slow?", icon: "stethoscope", section: String(localized: "Maintenance")),
        Page(item: .sleep, key: "sleep", title: "Sleep", icon: "moon.zzz", section: String(localized: "Maintenance")),
        Page(item: .startup, key: "startup", title: "Startup Items", icon: "power", section: String(localized: "Maintenance")),
    ]

    private static func metricPage(_ metric: Metric) -> Page {
        Page(item: .metric(metric), key: "metric:\(metric.rawValue)", title: metric.title, icon: metric.systemImage, section: String(localized: "Resources"))
    }

    /// Pages that can be hidden (Overview always stays).
    static var customizable: [(key: String, title: String)] {
        pages.dropFirst().map { ($0.key, $0.title) }
    }

    var key: String { Self.pages.first { $0.item == self }?.key ?? "overview" }
    static func from(_ key: String) -> SidebarItem { pages.first { $0.key == key }?.item ?? .overview }
}

struct ContentView: View {
    @Environment(Monitor.self) private var monitor
    @Environment(AppServices.self) private var services
    @SceneStorage("sidebarSelection") private var stored = "overview"
    @AppStorage("hiddenPages") private var hiddenPages = ""
    /// Page shown when the window opens; empty means the page that was open last.
    @AppStorage("startPage") private var startPage = ""
    @AppStorage("accentColor") private var accent = "system"
    @AppStorage("showsBatteryPage") private var showsBatteryPage = true
    @Environment(\.uiScale) private var uiScale

    private let sections = ["", String(localized: "Resources"), String(localized: "Tools"), String(localized: "Maintenance")]

    /// Battery only on Macs (or with a UPS or accessories) that have one.
    private var hasBattery: Bool { monitor.snapshot.battery != nil || !monitor.snapshot.ups.isEmpty || !services.accessories.isEmpty }

    private func visiblePages(in section: String) -> [SidebarItem.Page] {
        SidebarItem.sidebarPages(hidden: hiddenPages, hasBattery: hasBattery).filter { $0.section == section }
    }

    /// The open page's tabs, when its group has more than one visible page.
    private var tabs: [SidebarItem.Page] {
        let group = (selection ?? .overview).group
        guard group.count > 1 else { return [] }
        let shown = Set(SidebarItem.visible(hidden: hiddenPages, hasBattery: hasBattery).map(\.key))
        // The open page always has a tab, also when it is hidden and was reached through ⌘K.
        return SidebarItem.pages.filter { group.contains($0.item) && (shown.contains($0.key) || $0.item == selection) }
    }

    /// The sidebar highlights the row that stands for the open page's group.
    private var sidebarSelection: Binding<SidebarItem?> {
        Binding(get: {
            let rows = SidebarItem.sidebarPages(hidden: hiddenPages, hasBattery: hasBattery)
            return rows.first { row in tabs.contains { $0.item == row.item } }?.item ?? selection
        }, set: { selection = $0 })
    }

    @ViewBuilder private func row(_ page: SidebarItem.Page) -> some View {
        Label { Text(LocalizedStringKey(page.title)) } icon: {
            // The sidebar's vibrant icons come out nearly black in snapshots of the dark window.
            if SnapshotRunner.isActive { Image(systemName: page.icon).foregroundStyle(Color(nsColor: .secondaryLabelColor)) } else { Image(systemName: page.icon) }
        }
            .scaledBaseFont()
            .badge(badge(for: page.item))
            .tag(page.item)
    }
    @State private var selection: SidebarItem? = .overview

    var body: some View {
        NavigationSplitView {
            List(selection: sidebarSelection) {
                ForEach(sections, id: \.self) { section in
                    if section.isEmpty {
                        ForEach(visiblePages(in: section), id: \.key) { row($0) }
                    } else {
                        Section(LocalizedStringKey(section)) {
                            ForEach(visiblePages(in: section), id: \.key) { row($0) }
                        }
                    }
                }
            }
            .navigationSplitViewColumnWidth(min: 190 * uiScale, ideal: 210 * uiScale)
        } detail: {
            // A hidden or fully covered window renders nothing: charts would otherwise redraw every sample.
            if monitor.windowVisible {
                // An opaque window background (instead of the translucent default) also keeps snapshots faithful.
                VStack(spacing: 0) {
                    if tabs.count > 1 {
                        Picker("", selection: $selection) {
                            ForEach(tabs, id: \.key) { Text($0.localizedTitle).tag(Optional($0.item)) }
                        }
                        .pickerStyle(.segmented).labelsHidden().fixedSize()
                        .padding(.top, 14).padding(.bottom, 2)
                        .accessibilityLabel("Pages")
                    }
                    detail.frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .scaledBaseFont().background(Color(nsColor: .windowBackgroundColor))
            } else {
                Color.clear
            }
        }
        .overlay(alignment: .top) {
            if services.showsQuickSearch {
                ZStack(alignment: .top) {
                    Color.black.opacity(0.12).ignoresSafeArea().onTapGesture { services.showsQuickSearch = false }
                    QuickSearchView { services.showsQuickSearch = false }.padding(.top, 70)
                }
            }
        }
        .sheet(isPresented: Bindable(services).showsWelcome) {
            WelcomeView { services.showsWelcome = false }.environment(monitor).environment(services)
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { services.showsQuickSearch.toggle() } label: { Label("Search…", systemImage: "magnifyingglass") }
                    .help("Search pages, apps and actions (⌘K)")
            }
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    Button("Save Share Card (Light)") { exportCard(dark: false) }
                    Button("Save Share Card (Dark)") { exportCard(dark: true) }
                    Divider()
                    Button("Copy Dashboard") { ShareCard.copyDashboard() }
                } label: {
                    Label("Export", systemImage: "square.and.arrow.up")
                }
                .help("Save a 1200 × 630 image of your Mac's state")
            }
            // Without the Dock icon there is no app menu, so ⌘, alone is easy to miss.
            ToolbarItem(placement: .primaryAction) {
                Button { WindowOpener.openSettings() } label: {
                    Label("Settings", systemImage: "gearshape")
                }
                .help("Settings (⌘,)")
            }
            ToolbarItem(placement: .status) {
                Text("\(monitor.snapshot.processCount) processes · up \(Format.duration(monitor.snapshot.uptime))")
                    .appFont(.caption).foregroundStyle(.secondary)
            }
        }
        .frame(minWidth: 820, minHeight: 560)
        .background(WindowActionsCapture())
        .tint(AccentChoice.color(accent))
        .background(WindowVisibilityTracker { visible in
            // Snapshot runs render offscreen-ish windows that macOS may report as covered.
            monitor.windowVisible = visible || SnapshotRunner.isActive
        })
        .onAppear { selection = Self.decode(startPage.isEmpty ? stored : startPage) }
        .onDisappear { monitor.windowVisible = false }
        // For the Go menu, which must not follow every sample. The first snapshot is still empty.
        .onChange(of: monitor.sampleCount > 1 ? hasBattery : nil, initial: true) { _, has in if let has { showsBatteryPage = has } }
        .onChange(of: selection) { _, new in stored = Self.encode(new ?? .overview) }
        .onChange(of: services.requestedPage, initial: true) { _, page in
            guard let page else { return }
            selection = Self.decode(page)
            services.requestedPage = nil
        }
        .onReceive(NotificationCenter.default.publisher(for: SnapshotRunner.selectNotification)) { note in
            if let page = note.object as? String { selection = Self.decode(page) }
        }
    }

    @ViewBuilder private var detail: some View {
        switch selection ?? .overview {
        case .overview: OverviewView(selection: $selection).navigationTitle("Overview")
        case .metric(let metric): MetricDetailView(metric: metric).id(metric)
        case .battery: BatteryView()
        case .sensors: SensorsView()
        case .projects: ProjectsView()
        case .history: HistoryView()
        case .alerts: AlertsView()
        case .sound: SoundView()
        case .diagnosis: DiagnosisView(selection: $selection)
        case .startup: StartupItemsView()
        case .storage: StorageView()
        case .weekly: WeeklyReportView()
        case .automations: AutomationsView()
        case .sessions: SessionsView()
        case .sleep: SleepView()
        case .connections: ConnectionsView()
        case .otherMacs: OtherMacsView()
        }
    }

    private func exportCard(dark: Bool) {
        if let url = ShareCard.export(monitor.snapshot, dark: dark) {
            NSWorkspace.shared.activateFileViewerSelecting([url])
        }
    }

    private func badge(for item: SidebarItem) -> Text? {
        let s = monitor.snapshot
        switch item {
        case .metric(.cpu): return Text(Format.percent(s.cpu.total))
        case .metric(.memory): return Text(Format.memory(s.memory.used))
        case .metric(.gpu): return s.gpu.map { Text(Format.percent($0.utilization)) }
        case .sensors: return s.sensors.cpuTemperature.map { Text(Format.temperature($0, unit: false)) }
        case .projects:
            let count = services.projects.projects.flatMap(\.servers).count
            return count > 0 ? Text("\(count)") : nil
        case .history:
            return services.recording == nil ? nil : Text("REC").foregroundStyle(.red)
        case .alerts where !services.pendingAutomations.isEmpty:
            return Text("\(services.pendingAutomations.count)").foregroundStyle(.orange)
        case .alerts:
            let count = services.alerts.filter { $0.date > Date().addingTimeInterval(-86_400) }.count
            return count > 0 ? Text("\(count)") : nil
        case .automations:
            return services.pendingAutomations.isEmpty ? nil : Text("\(services.pendingAutomations.count)")
        case .sessions:
            return services.recording == nil ? nil : Text("REC").foregroundStyle(.red)
        default: return nil
        }
    }

    static func encode(_ item: SidebarItem) -> String { item.key }
    static func decode(_ string: String) -> SidebarItem { SidebarItem.from(string) }
}

/// Reports whether the window is actually on screen (not ordered out, minimized or fully covered).
struct WindowVisibilityTracker: NSViewRepresentable {
    let onChange: (Bool) -> Void

    func makeNSView(context: Context) -> TrackingView {
        let view = TrackingView()
        view.onChange = onChange
        return view
    }

    func updateNSView(_ view: TrackingView, context: Context) { view.onChange = onChange }

    final class TrackingView: NSView {
        var onChange: ((Bool) -> Void)?
        private var observers: [NSObjectProtocol] = []

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            observers.forEach(NotificationCenter.default.removeObserver)
            observers = []
            guard let window else { onChange?(false); return }
            let names: [Notification.Name] = [NSWindow.didChangeOcclusionStateNotification, NSWindow.willCloseNotification,
                                              NSWindow.didMiniaturizeNotification, NSWindow.didDeminiaturizeNotification]
            for name in names {
                observers.append(NotificationCenter.default.addObserver(forName: name, object: window, queue: .main) { [weak self] note in
                    self?.report(closing: note.name == NSWindow.willCloseNotification)
                })
            }
            report(closing: false)
        }

        private func report(closing: Bool) {
            guard let window else { return }
            let visible = !closing && window.isVisible && window.occlusionState.contains(.visible) && !window.isMiniaturized
            DispatchQueue.main.async { self.onChange?(visible) }
        }

        deinit { observers.forEach(NotificationCenter.default.removeObserver) }
    }
}
