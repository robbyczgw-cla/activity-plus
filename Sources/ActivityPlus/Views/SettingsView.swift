import UniformTypeIdentifiers
import ActivityCore
import ServiceManagement
import SwiftUI

/// Settings, one tab per area. Almost every look and behavior can be changed here.
struct SettingsView: View {
    @AppStorage("settingsTab") private var tab = "general"

    var body: some View {
        TabView(selection: $tab) {
            GeneralSettings().tabItem { Label("General", systemImage: "gearshape") }.tag("general")
            MenuBarSettings().tabItem { Label("Menu Bar", systemImage: "menubar.rectangle") }.tag("menuBar")
            PanelSettings().tabItem { Label("Panel", systemImage: "rectangle.grid.3x2") }.tag("panel")
            WindowSettings().tabItem { Label("Window", systemImage: "macwindow") }.tag("window")
            UnitsSettings().tabItem { Label("Units", systemImage: "ruler") }.tag("units")
            PerformanceSettings().tabItem { Label("Performance", systemImage: "gauge.with.dots.needle.33percent") }.tag("performance")
            SharingSettings().tabItem { Label("Sharing", systemImage: "desktopcomputer.and.macbook") }.tag("sharing")
            UpdatesSettings().tabItem { Label("Updates", systemImage: "arrow.down.circle") }.tag("updates")
        }
        // Resizable: the Menu Bar tab in particular has more in it than fits a small window.
        .frame(minWidth: 640, idealWidth: 720, maxWidth: .infinity, minHeight: 460, idealHeight: 640, maxHeight: .infinity)
    }
}

// MARK: - General

private struct GeneralSettings: View {
    @Environment(Monitor.self) private var monitor
    @State private var presence = AppPresence.current
    @AppStorage("openWindowAtLaunch") private var openWindowAtLaunch = true
    @AppStorage("accentColor") private var accent = "system"
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled

    var body: some View {
        @Bindable var monitor = monitor
        Form {
            Section("Measuring") {
                Picker("Refresh every", selection: $monitor.interval) {
                    Text("1 second").tag(1.0)
                    Text("2 seconds").tag(2.0)
                    Text("3 seconds").tag(3.0)
                    Text("5 seconds").tag(5.0)
                    Text("10 seconds").tag(10.0)
                }
                Text("With no window or panel open, Activity+ measures at most every 5 seconds to save energy.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Startup") {
                Toggle("Open at login", isOn: $launchAtLogin)
                    .onChange(of: launchAtLogin) { _, enabled in
                        do {
                            if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                        } catch {
                            launchAtLogin = SMAppService.mainApp.status == .enabled
                        }
                    }
                Toggle("Open the window at launch", isOn: $openWindowAtLaunch)
                Picker("Show Activity+ in", selection: $presence) {
                    ForEach(AppPresence.allCases) { Text($0.title).tag($0) }
                }
                .onChange(of: presence) { _, value in
                    UserDefaults.standard.set(value.rawValue, forKey: AppPresence.key)
                    AppPresence.apply(value)
                }
                Text(presenceHint).font(.caption).foregroundStyle(.secondary)
            }
            HelperSection()
            CheckUpSettingsSection()
            Section("Backup") {
                HStack {
                    Button("Export Settings…", action: exportSettings)
                    Button("Import Settings…", action: importSettings)
                    Spacer()
                }
                Text("Menu bar, panel, alert rules, automations and performance switches in one file, for another Mac or a fresh start. History stays on this Mac.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Look") {
                Picker("Accent color", selection: $accent) {
                    ForEach(AccentChoice.allCases) { choice in
                        HStack {
                            Circle().fill(choice.color ?? .accentColor).frame(width: 10, height: 10)
                            Text(choice.title)
                        }
                        .tag(choice.rawValue)
                    }
                }
            }
        }
        .formStyle(.grouped)
    }

    private func exportSettings() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "Activity+ Settings.plist"
        panel.allowedContentTypes = [.propertyList]
        guard panel.runModal() == .OK, let url = panel.url,
              let domain = UserDefaults.standard.persistentDomain(forName: Bundle.main.bundleIdentifier ?? "at.hifiteam.activityplus"),
              let data = try? SettingsBackup.export(domain) else { return }
        try? data.write(to: url, options: .atomic)
    }

    private func importSettings() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.propertyList]
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url, let data = try? Data(contentsOf: url) else { return }
        let settings: [String: Any]
        do { settings = try SettingsBackup.settings(from: data) } catch {
            let alert = NSAlert(error: error)
            alert.runModal()
            return
        }
        let confirm = NSAlert()
        confirm.messageText = String(localized: "Replace your settings with \"\(url.lastPathComponent)\"?")
        confirm.informativeText = String(localized: "\(settings.count) settings are replaced: menu bar, panel, alert rules, automations and performance switches. Your history stays. Activity+ restarts to apply them.")
        confirm.addButton(withTitle: String(localized: "Replace and Restart"))
        confirm.addButton(withTitle: String(localized: "Cancel"))
        guard confirm.runModal() == .alertFirstButtonReturn else { return }
        let defaults = UserDefaults.standard
        if let domain = defaults.persistentDomain(forName: Bundle.main.bundleIdentifier ?? "") {
            for key in domain.keys where SettingsBackup.isPortable(key) { defaults.removeObject(forKey: key) }
        }
        for (key, value) in settings { defaults.set(value, forKey: key) }
        defaults.synchronize()
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.createsNewApplicationInstance = true
        NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: configuration) { _, _ in
            DispatchQueue.main.async { NSApp.terminate(nil) }
        }
    }

    private var presenceHint: String {
        switch presence {
        case .both: String(localized: "Click a menu bar item for the panel, or use the Dock icon for the window.")
        case .menuBarOnly: String(localized: "No Dock icon. Open the window from any menu bar item (right-click → Open Activity+).")
        case .dockOnly: String(localized: "No menu bar items. Click the Dock icon to open the window; Activity+ keeps measuring in the background.")
        }
    }
}

enum AccentChoice: String, CaseIterable, Identifiable {
    case system, blue, purple, pink, red, orange, green, teal, graphite
    var id: String { rawValue }
    var title: String { rawValue == "system" ? "System" : rawValue.capitalized }
    var color: Color? {
        switch self {
        case .system: nil
        case .blue: .blue
        case .purple: .purple
        case .pink: .pink
        case .red: .red
        case .orange: .orange
        case .green: .green
        case .teal: .teal
        case .graphite: .gray
        }
    }

    static func color(_ raw: String) -> Color? { AccentChoice(rawValue: raw)?.color }
}

// MARK: - Menu bar

private struct MenuBarSettings: View {
    @Environment(Monitor.self) private var monitor
    @Environment(AppServices.self) private var services
    @State private var items = MenuBarItemStore.load()
    @State private var selection: UUID?
    @AppStorage("menuBarWarnWhenStrained") private var warn = true
    @AppStorage("hiddenPanelTabs") private var hiddenTabs = ""
    @AppStorage("menuBarLayout") private var layout = MenuBarLayout.automatic.rawValue
    private var status = MenuBarLayoutStatus.shared

    private var layoutNote: String? {
        if let showing = status.combinedShowing {
            return String(localized: "Even as one item they don't fit next to the notch, so the menu bar shows the first \(showing). The panel has them all.")
        }
        if status.autoCombined { return String(localized: "Not every item fit next to the notch, so they are shown as one. Click a value to open its tab.") }
        if status.hidden > 0 {
            return String(localized: "\(status.hidden) items are hidden, most likely behind the notch. Choose Combined, or Combine when they don't fit.")
        }
        return nil
    }

    var body: some View {
        ScrollView {
        VStack(alignment: .leading, spacing: 12) {
            if !AppPresence.current.showsMenuBar {
                Label("The menu bar is off (General → Show Activity+ in → Dock only). These items appear once you turn it back on.",
                      systemImage: "info.circle")
                    .font(.callout).foregroundStyle(.secondary)
            }
            HStack {
                Picker("Items", selection: $layout) {
                    ForEach(MenuBarLayout.allCases) { Text($0.title).tag($0.rawValue) }
                }
                .frame(width: 330)
                .onChange(of: layout) { _, _ in NotificationCenter.default.post(name: MenuBarItemStore.changed, object: nil) }
                Spacer()
            }
            if let note = layoutNote {
                Label(note, systemImage: "info.circle").font(.callout).foregroundStyle(.secondary)
            }
            // Live preview of the whole menu bar, in the order it appears (left to right).
            HStack(spacing: 10) {
                Spacer()
                ForEach(items) { item in
                    MenuBarWidget(config: item, reading: ModuleReading.read(item, monitor: monitor, services: services), ink: .primary)
                        .padding(.horizontal, 5).padding(.vertical, 3)
                        .background(selection == item.id ? Color.accentColor.opacity(0.2) : .clear, in: RoundedRectangle(cornerRadius: 5))
                        .onTapGesture { selection = item.id }
                }
            }
            .padding(8)
            .background(.bar, in: RoundedRectangle(cornerRadius: 8))

            HSplitView {
                VStack(spacing: 0) {
                    List(selection: $selection) {
                        ForEach(items) { item in
                            Label(item.displayTitle + " · " + item.style.title, systemImage: item.module.systemImage).tag(item.id)
                        }
                        .onMove { from, to in
                            items.move(fromOffsets: from, toOffset: to)
                            save()
                        }
                    }
                    HStack {
                        Menu {
                            ForEach(MenuBarItemConfig.Module.allCases) { module in
                                Button(module.title) {
                                    let item = MenuBarItemConfig(module: module, style: module.styles[0])
                                    items.append(item)
                                    selection = item.id
                                    save()
                                }
                            }
                        } label: { Image(systemName: "plus") }
                        .menuStyle(.borderlessButton).fixedSize()
                        Button {
                            items.removeAll { $0.id == selection }
                            selection = items.first?.id
                            save()
                        } label: { Image(systemName: "minus") }
                        .buttonStyle(.borderless)
                        .disabled(selection == nil || items.count <= 1)
                        .help(items.count <= 1 ? "Keep at least one item so Activity+ stays reachable" : "Remove item")
                        Spacer()
                        Menu("Presets") {
                            ForEach(MenuBarItemConfig.Preset.allCases) { preset in
                                Button(preset.title) {
                                    items = preset.items
                                    selection = items.first?.id
                                    save()
                                }
                            }
                        }
                        .menuStyle(.borderlessButton).fixedSize()
                    }
                    .padding(6)
                }
                .frame(minWidth: 200, idealWidth: 220)

                Group {
                    if let index = items.firstIndex(where: { $0.id == selection }) {
                        ItemEditor(item: $items[index]).onChange(of: items[index]) { _, _ in save() }
                    } else {
                        Text("Select an item to change how it looks.").foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
                .frame(minWidth: 320)
            }
            // Inside a scroll view the split view needs a height of its own.
            .frame(height: 340)

            Toggle("Turn the first item into a warning sign while the Mac is under strain", isOn: $warn)
            NotchSettingsSection()
        }
        .padding(16)
        }
        .onAppear { selection = selection ?? items.first?.id }
        .onReceive(NotificationCenter.default.publisher(for: MenuBarItemStore.changed)) { _ in
            let loaded = MenuBarItemStore.load()
            if loaded != items {
                items = loaded
                if let selection, !loaded.contains(where: { $0.id == selection }) {
                    self.selection = loaded.first?.id
                }
            }
        }
    }

    private func save() { MenuBarItemStore.save(items) }
}

private struct ItemEditor: View {
    @Binding var item: MenuBarItemConfig

    var body: some View {
        Form {
            Picker("Shows", selection: $item.module) {
                ForEach(MenuBarItemConfig.Module.allCases) { Label($0.title, systemImage: $0.systemImage).tag($0) }
            }
            .onChange(of: item.module) { _, module in
                if !module.styles.contains(item.style) { item.style = module.styles[0] }
            }
            Picker("Style", selection: $item.style) {
                ForEach(item.module.styles) { Text($0.title).tag($0) }
            }
            if item.module == .memory {
                Picker("Figure", selection: $item.memoryFigure) {
                    ForEach(MenuBarItemConfig.MemoryFigure.allCases) { Text($0.title).tag($0) }
                }
            }
            if item.module == .disk {
                Picker("Figure", selection: $item.diskFigure) {
                    ForEach(MenuBarItemConfig.DiskFigure.allCases) { Text($0.title).tag($0) }
                }
            }
            if item.module == .battery {
                Toggle("Watts while charging or discharging", isOn: $item.batteryShowsPower)
            }
            if item.module == .clock {
                Toggle("Seconds", isOn: $item.clockShowsSeconds)
                TextField("Time zones", text: Binding(
                    get: { item.timeZones.joined(separator: ", ") },
                    set: { item.timeZones = $0.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { TimeZone(identifier: $0) != nil } }),
                    prompt: Text("e.g. America/New_York, Asia/Tokyo"))
            }
            if item.module == .sensor {
                MenuBarSensorPickerSection(item: $item)
            }
            if item.module != .status && item.module != .clock {
                Toggle(item.style == .text || item.style == .labeled ? "Show label" : "Show the value next to it", isOn: $item.showLabel)
                TextField("Label", text: $item.customLabel, prompt: Text(item.defaultLabel))
                Toggle("Decimals", isOn: $item.showDecimals)
                if ![.icon, .battery].contains(item.style) { Toggle("Symbol in front", isOn: $item.showIcon) }
            }
            Picker("Color", selection: $item.colorMode) {
                ForEach(MenuBarItemConfig.ColorMode.allCases) { Text($0.title).tag($0) }
            }
            if item.colorMode == .fixed {
                ColorPicker("Color", selection: Binding(get: { Color(hex: item.fixedColor) }, set: { item.fixedColor = $0.hexString }), supportsOpacity: false)
            }
            if [.cpu, .memory, .gpu, .network, .temperature, .fans, .power, .sensor].contains(item.module) {
                Picker("Only show when above", selection: $item.hideBelowPercent) {
                    Text("Always show").tag(0.0)
                    Text("25 %").tag(25.0)
                    Text("50 %").tag(50.0)
                    Text("75 %").tag(75.0)
                }
                .help("Keeps the menu bar clean: the item appears only while the value is high.")
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: - Window

private struct WindowSettings: View {
    @AppStorage("hiddenPages") private var hiddenPages = ""
    @AppStorage("overviewCards") private var cardOrder = OverviewCard.defaultOrder
    @AppStorage("hiddenOverviewCards") private var hiddenCards = ""
    @AppStorage("textSize") private var textSize = TextSize.standard.rawValue
    @AppStorage("density") private var density = Density.normal.rawValue
    @AppStorage("startPage") private var startPage = ""
    @AppStorage("chartMinutes") private var chartMinutes = 10

    var body: some View {
        Form {
            Section {
                Picker("Text size", selection: $textSize) {
                    ForEach(TextSize.allCases) { Text($0.title).tag($0.rawValue) }
                }
                Picker("Density", selection: $density) {
                    ForEach(Density.allCases) { Text($0.title).tag($0.rawValue) }
                }
            } header: {
                Text("Appearance")
            } footer: {
                Text("Applies to the main window. The menu bar panel and share cards keep their size.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section {
                Picker("When the window opens", selection: $startPage) {
                    Text("The page that was open last").tag("")
                    Divider()
                    ForEach(SidebarItem.pages, id: \.key) { page in
                        Text(LocalizedStringKey(page.title)).tag(page.key)
                    }
                }
                Picker("Charts show the last", selection: $chartMinutes) {
                    ForEach([5, 10, 30, 60], id: \.self) { Text("\($0) minutes").tag($0) }
                }
            } header: {
                Text("Behavior")
            } footer: {
                Text("The chart range applies to the large charts on the detail pages; the small curves on the overview always show about ten minutes.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Sidebar") {
                ForEach(SidebarItem.customizable, id: \.key) { page in
                    Toggle(LocalizedStringKey(page.title), isOn: toggle(key: page.key, in: $hiddenPages))
                }
            }
            Section("Overview cards (drag to reorder)") {
                List {
                    ForEach(OverviewCard.ordered(cardOrder)) { card in
                        Toggle(card.title, isOn: toggle(key: card.rawValue, in: $hiddenCards))
                    }
                    .onMove { from, to in
                        var order = OverviewCard.ordered(cardOrder)
                        order.move(fromOffsets: from, toOffset: to)
                        cardOrder = order.map(\.rawValue).joined(separator: ",")
                    }
                }
                .frame(minHeight: 230)
                Button("Reset order") { cardOrder = OverviewCard.defaultOrder }
            }
        }
        .formStyle(.grouped)
    }

    /// A toggle that is on when `key` is NOT in the comma-separated hidden list.
    private func toggle(key: String, in list: Binding<String>) -> Binding<Bool> {
        Binding(
            get: { !list.wrappedValue.split(separator: ",").map(String.init).contains(key) },
            set: { visible in
                var hidden = Set(list.wrappedValue.split(separator: ",").map(String.init))
                if visible { hidden.remove(key) } else { hidden.insert(key) }
                list.wrappedValue = hidden.sorted().joined(separator: ",")
            })
    }
}

// MARK: - Units

private struct UnitsSettings: View {
    @AppStorage("temperatureUnit") private var temperature = Format.TemperatureUnit.celsius.rawValue
    @AppStorage("networkInBits") private var bits = false

    var body: some View {
        Form {
            Picker("Temperature", selection: $temperature) {
                Text("Celsius (°C)").tag(Format.TemperatureUnit.celsius.rawValue)
                Text("Fahrenheit (°F)").tag(Format.TemperatureUnit.fahrenheit.rawValue)
            }
            Picker("Network speed", selection: $bits) {
                Text("Bytes (MB/s)").tag(false)
                Text("Bits (Mbit/s), like internet plans").tag(true)
            }
        }
        .formStyle(.grouped)
        .onChange(of: temperature) { _, _ in UnitPreferences.apply() }
        .onChange(of: bits) { _, _ in UnitPreferences.apply() }
    }
}

enum UnitPreferences {
    static func apply() {
        let defaults = UserDefaults.standard
        Format.temperatureUnit = Format.TemperatureUnit(rawValue: defaults.string(forKey: "temperatureUnit") ?? "") ?? .celsius
        Format.networkInBits = defaults.bool(forKey: "networkInBits")
    }
}

// MARK: - Updates & privacy

private struct UpdatesSettings: View {
    var body: some View {
        Form {
            Section("Updates") {
                Toggle("Check for updates automatically", isOn: Binding(
                    get: { Updates.shared.updater.automaticallyChecksForUpdates },
                    set: { Updates.shared.updater.automaticallyChecksForUpdates = $0 }))
                CheckForUpdatesButton()
            }
            Section("Privacy") {
                Text("Activity+ keeps everything on this Mac. It has no account and no analytics. Its only network request is the daily update check, which you can turn off above.")
                    .font(.callout).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}

/// Optional privileged helper for exact figures of system processes.
private struct HelperSection: View {
    @State private var helper = HelperClient.shared
    @Environment(Monitor.self) private var monitor

    var body: some View {
        Section("Exact figures for system processes") {
            HStack {
                switch helper.state {
                case .running:
                    Label("Helper installed", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                    Spacer()
                    Button("Remove") { helper.uninstall() }
                case .notResponding:
                    Label("The helper is installed but doesn't answer", systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                    Spacer()
                    Button("Reinstall") { helper.reinstall() }
                case .needsApproval:
                    Label("Allow “Activity+” in Login Items", systemImage: "exclamationmark.circle.fill").foregroundStyle(.orange)
                    Spacer()
                    Button("Open System Settings") { SMAppService.openSystemSettingsLoginItems() }
                case .notInstalled:
                    Text("\(monitor.snapshot.restrictedProcessCount) system processes show only CPU and memory.")
                    Spacer()
                    Button("Install Helper…") { helper.install() }
                case .unavailable(let reason):
                    Text(reason).foregroundStyle(.secondary)
                }
            }
            Text("A small helper that runs with administrator rights and only reads process counters (memory footprint, disk and energy) that macOS hides from apps for system processes. It cannot quit or change anything. macOS asks you to allow it once.")
                .font(.caption).foregroundStyle(.secondary)
            if let error = helper.lastError { Text(error).font(.caption).foregroundStyle(.red) }
        }
        .onAppear { helper.refresh() }
    }
}

// MARK: - Performance

/// Switches for everything that costs noticeable CPU or energy. Costs measured on an M1 Max with ~900 processes.
private struct PerformanceSettings: View {
    @AppStorage("perf.perAppNetwork") private var perAppNetwork = true
    @AppStorage("perf.perAppGPU") private var perAppGPU = true
    @AppStorage("perf.sensors") private var sensors = true
    @AppStorage("perf.chip") private var chip = true
    @AppStorage("perf.drives") private var drives = true
    @AppStorage("perf.networkDetails") private var networkDetails = true
    @AppStorage("perf.devServers") private var devServers = true
    @AppStorage("perf.hangs") private var hangs = true
    @AppStorage("perf.insights") private var insights = true
    @AppStorage("perf.connectionQuality") private var connectionQuality = false
    @AppStorage("perf.systemLog") private var systemLog = true
    @AppStorage("perf.backgroundInterval") private var backgroundInterval = 5.0

    var body: some View {
        Form {
            Section {
                Picker("With no window open, measure every", selection: $backgroundInterval) {
                    Text("5 seconds").tag(5.0)
                    Text("10 seconds").tag(10.0)
                    Text("30 seconds").tag(30.0)
                    Text("1 minute").tag(60.0)
                }
                Text("While only the menu bar is shown, clocks, drives, network details and (unless a menu bar item shows them) temperatures are not read at all.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Measurements") {
                row(String(localized: "Network use per app"), String(localized: "Runs nettop, a separate process. Without it, per-app network figures, alerts and history stay empty."), "high", $perAppNetwork)
                row(String(localized: "GPU use per app"), String(localized: "Walks every graphics client in the system registry."), "medium", $perAppGPU)
                row(String(localized: "Temperatures and fans"), String(localized: "Reads about 60 sensors every 10 seconds."), "medium", $sensors)
                if IOReportSampler.isSupported {
                    row(String(localized: "Clock speeds and chip power"), String(localized: "IOReport, only while a window or the panel is open."), "low", $chip)
                }
                row(String(localized: "Drives and SSD health"), String(localized: "Only while a window or the panel is open."), "low", $drives)
                row(String(localized: "Network details"), String(localized: "Interfaces, Wi-Fi and router, every 10 seconds while you look."), "low", $networkDetails)
            }
            Section("Background features") {
                row(String(localized: "Dev servers and ports"), String(localized: "Runs lsof every 5 seconds while you look, every minute otherwise."), "medium", $devServers)
                row(String(localized: "Freeze detection"), String(localized: "Asks WindowServer about every open app every few seconds."), "medium", $hangs)
                row(String(localized: "Unusual activity and leaks"), String(localized: "Compares apps with their history once a minute."), "low", $insights)
                row("Connection quality", String(localized: "Pings your router every 30 seconds (and a host you choose on the Network page). Off by default."), "low", $connectionQuality)
                row(String(localized: "Apps macOS stopped"), String(localized: "Reads the system log: about a minute of CPU the first time, then a few seconds every 30 minutes. Takes effect at the next launch."), "medium", $systemLog)
            }
        }
        .formStyle(.grouped)
        .onChange(of: [perAppNetwork, perAppGPU, sensors, chip, drives, networkDetails, devServers, hangs, insights, connectionQuality, systemLog]) { _, _ in Performance.notify() }
        .onChange(of: backgroundInterval) { _, _ in Performance.notify() }
    }

    private func row(_ title: String, _ detail: String, _ cost: String, _ isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(LocalizedStringKey(title))
                    Text(cost == "high" ? String(localized: "high cost") : cost == "medium" ? String(localized: "medium cost") : String(localized: "low cost"))
                        .font(.caption2.weight(.semibold))
                        .padding(.horizontal, 5).padding(.vertical, 1)
                        .background((cost == "high" ? Color.orange : cost == "medium" ? Color.yellow : Color.green).opacity(0.2), in: Capsule())
                }
                Text(LocalizedStringKey(detail)).font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}
