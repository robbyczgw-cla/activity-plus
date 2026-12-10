import ActivityCore
import AppKit
import SwiftUI

// MARK: - Config & store helpers for single-sensor menu bar items

extension MenuBarItemConfig {
    /// Human-readable name for the Settings list and menu bar tooltip.
    var displayTitle: String {
        if module == .sensor {
            if let sensorLabel, !sensorLabel.isEmpty { return sensorLabel }
            if let sensorID, !sensorID.isEmpty { return sensorID }
        }
        return module.title
    }

    /// Default short label when `customLabel` is empty.
    var defaultLabel: String {
        if module == .sensor {
            let short = MenuBarSensor.shortLabel(name: sensorLabel, id: sensorID)
            if !short.isEmpty { return short }
        }
        return module.shortLabel
    }

    /// Creates a ready-to-use menu bar item for a single hardware sensor.
    static func sensor(for reading: SensorReading) -> MenuBarItemConfig {
        var item = MenuBarItemConfig(module: .sensor, style: .labeled)
        item.sensorID = reading.id
        item.sensorLabel = reading.name
        return item
    }
}

extension MenuBarItemStore {
    /// Sensor IDs currently configured as `.sensor` menu bar items.
    static func pinnedSensorIDs(from items: [MenuBarItemConfig] = load()) -> Set<String> {
        Set(items.filter { $0.module == .sensor }.compactMap(\.sensorID).filter { !$0.isEmpty })
    }

    /// Pins a sensor to the menu bar if not already present, or removes it if pinned.
    static func toggleSensor(_ reading: SensorReading) {
        var items = load()
        if items.contains(where: { $0.module == .sensor && $0.sensorID == reading.id }) {
            items.removeAll { $0.module == .sensor && $0.sensorID == reading.id }
            // Never end up with an empty menu bar: Activity+ would become unreachable.
            if items.isEmpty { items = [.quick(.status)] }
        } else {
            items.removeAll { $0.module == .status }
            items.append(.sensor(for: reading))
        }
        save(items)
    }
}

// MARK: - Right-click quick menu submenu for pinned sensors

extension StatusItemsController {
    func addSensorsSubmenu(to menu: NSMenu, configs: [MenuBarItemConfig]) {
        let pinned = configs.filter { $0.module == .sensor }
        let entry = NSMenuItem(title: String(localized: "Sensors"), action: nil, keyEquivalent: "")
        entry.image = NSImage(systemSymbolName: MenuBarItemConfig.Module.sensor.systemImage, accessibilityDescription: nil)
        entry.state = pinned.isEmpty ? .off : .on
        let submenu = NSMenu()
        for config in pinned {
            let item = NSMenuItem(title: config.displayTitle, action: #selector(removeSensorItem(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = config.id.uuidString
            item.state = .on
            submenu.addItem(item)
        }
        if !pinned.isEmpty { submenu.addItem(.separator()) }
        let choose = NSMenuItem(title: String(localized: "Choose Sensor…"), action: #selector(openSensorSettings), keyEquivalent: "")
        choose.target = self
        submenu.addItem(choose)
        entry.submenu = submenu
        menu.addItem(entry)
    }

    @objc private func removeSensorItem(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let id = UUID(uuidString: raw) else { return }
        var items = MenuBarItemStore.load()
        items.removeAll { $0.id == id }
        if items.isEmpty { items = [.quick(.status)] }
        MenuBarItemStore.save(items)
    }

    @objc private func openSensorSettings() {
        WindowOpener.openSettings(tab: "menuBar")
    }
}

// MARK: - Settings → Menu Bar searchable & grouped sensor picker

struct MenuBarSensorPickerSection: View {
    @Binding var item: MenuBarItemConfig
    @Environment(Monitor.self) private var monitor
    @State private var search = ""
    @State private var kind: SensorReading.Kind? = nil
    @State private var showRaw = false

    private var selectedReading: SensorReading? {
        MenuBarSensor.find(id: item.sensorID, in: monitor.snapshot.sensorList)
    }

    private var groups: [MenuBarSensor.SensorGroup] {
        MenuBarSensor.grouped(monitor.snapshot.sensorList, kind: kind, query: search, includeUnnamed: showRaw)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Sensor")
                Spacer()
                if let reading = selectedReading {
                    Text(reading.name).lineLimit(1).foregroundStyle(.secondary)
                    Text(MenuBarSensor.formatDetailed(reading)).monospacedDigit().foregroundStyle(.secondary)
                } else if let sensorID = item.sensorID, !sensorID.isEmpty {
                    Text(item.sensorLabel ?? sensorID).lineLimit(1).foregroundStyle(.secondary)
                    Text("–").foregroundStyle(.secondary)
                } else {
                    Text("None selected").foregroundStyle(.secondary)
                }
            }

            if !Performance.sensors {
                Label("Sensors are turned off in Settings → Performance.", systemImage: "info.circle")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                HStack(spacing: 6) {
                    TextField("Search sensors…", text: $search)
                        .textFieldStyle(.roundedBorder)
                    Toggle("Unnamed", isOn: $showRaw)
                        .toggleStyle(.checkbox)
                        .help("Also show SMC keys without a known name")
                }

                Picker("", selection: $kind) {
                    Text("All").tag(SensorReading.Kind?.none)
                    ForEach(MenuBarSensor.kindOrder, id: \.self) { k in
                        Text(shortKindTitle(k)).tag(Optional(k))
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()

                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        if monitor.snapshot.sensorList.isEmpty {
                            HStack(spacing: 6) {
                                ProgressView().controlSize(.small)
                                Text("Reading sensors…").font(.caption).foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity, alignment: .center)
                            .padding(.vertical, 24)
                        } else if groups.isEmpty {
                            Text("No matching sensors.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, alignment: .center)
                                .padding(.vertical, 24)
                        } else {
                            ForEach(groups) { group in
                                Text(group.title)
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.secondary)
                                    .padding(.horizontal, 6)
                                    .padding(.top, 6)
                                    .padding(.bottom, 2)
                                ForEach(group.readings) { reading in
                                    sensorRow(reading)
                                }
                            }
                        }
                    }
                    .padding(4)
                }
                .frame(height: 160)
                .background(.quaternary.opacity(0.25), in: RoundedRectangle(cornerRadius: 6))
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(.separator, lineWidth: 0.5))
            }
        }
        .onAppear {
            monitor.sensorPickerWanted = true
            monitor.refreshSensorListNow()
        }
        .onDisappear {
            monitor.sensorPickerWanted = false
        }
    }

    private func sensorRow(_ reading: SensorReading) -> some View {
        let selected = item.sensorID == reading.id
        return Button {
            item.sensorID = reading.id
            item.sensorLabel = reading.name
        } label: {
            HStack(spacing: 6) {
                Image(systemName: selected ? "checkmark" : MenuBarSensor.systemImage(for: reading.kind))
                    .font(.caption)
                    .foregroundStyle(selected ? Color.accentColor : .secondary)
                    .frame(width: 14)
                Text(reading.name)
                    .font(.callout)
                    .lineLimit(1)
                if kind == nil {
                    Text(reading.group)
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
                Text(MenuBarSensor.formatDetailed(reading))
                    .font(.callout)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
            .contentShape(Rectangle())
            .background(selected ? Color.accentColor.opacity(0.15) : .clear, in: RoundedRectangle(cornerRadius: 4))
        }
        .buttonStyle(.plain)
        .help(reading.id)
    }

    private func shortKindTitle(_ kind: SensorReading.Kind) -> String {
        switch kind {
        case .temperature: String(localized: "Temp")
        case .fan: String(localized: "Fan")
        case .power: String(localized: "Power")
        case .voltage: String(localized: "Volt")
        case .current: String(localized: "Curr")
        }
    }
}

// MARK: - SensorsView row pin action & context menu (main-window views: use .appFont & density)

struct SensorPinButton: View {
    let reading: SensorReading
    let pinnedIDs: Set<String>
    @State private var hovering = false

    private var isPinned: Bool { pinnedIDs.contains(reading.id) }

    var body: some View {
        Button {
            MenuBarItemStore.toggleSensor(reading)
        } label: {
            Image(systemName: isPinned ? "pin.fill" : "pin")
                .appFont(.caption)
                .foregroundStyle(isPinned ? Color.accentColor : (hovering ? Color.primary : Color.secondary.opacity(0.45)))
        }
        .buttonStyle(.borderless)
        .onHover { hovering = $0 }
        .help(isPinned ? "In Menu Bar — click to remove" : "Pin to Menu Bar")
        .accessibilityLabel(isPinned ? "In Menu Bar" : "Pin to Menu Bar")
    }
}

struct SensorPinContextMenu: View {
    let reading: SensorReading
    let pinnedIDs: Set<String>

    private var isPinned: Bool { pinnedIDs.contains(reading.id) }

    var body: some View {
        Button {
            MenuBarItemStore.toggleSensor(reading)
        } label: {
            Label(isPinned ? "Remove from Menu Bar" : "Pin to Menu Bar",
                  systemImage: isPinned ? "pin.slash" : "pin")
        }
    }
}
