import Foundation

/// Pure formatting, scaling, lookup, grouping, and history helpers for single-sensor menu bar items.
public enum MenuBarSensor {
    /// Grouped list of sensors for pickers.
    public struct SensorGroup: Identifiable, Hashable, Sendable {
        public let id: String
        public let title: String
        public let readings: [SensorReading]

        public init(id: String, title: String, readings: [SensorReading]) {
            self.id = id
            self.title = title
            self.readings = readings
        }
    }

    /// Preferred display order of sensor kinds in pickers.
    public static let kindOrder: [SensorReading.Kind] = [.temperature, .fan, .power, .voltage, .current]

    public static func kindTitle(_ kind: SensorReading.Kind) -> String {
        switch kind {
        case .temperature: String(localized: "Temperature")
        case .fan: String(localized: "Fan")
        case .power: String(localized: "Power")
        case .voltage: String(localized: "Voltage")
        case .current: String(localized: "Current")
        }
    }

    public static func systemImage(for kind: SensorReading.Kind?) -> String {
        switch kind {
        case .temperature: "thermometer.medium"
        case .fan: "fan"
        case .power: "bolt"
        case .voltage: "bolt.circle"
        case .current: "waveform.path.ecg"
        case nil: "gauge.medium"
        }
    }

    /// Looks up a configured sensor by its stable `SensorReading.id`.
    public static func find(id: String?, in readings: [SensorReading]) -> SensorReading? {
        guard let id, !id.isEmpty else { return nil }
        return readings.first { $0.id == id }
    }

    /// Compact value formatting for the menu bar; returns "–" when the sensor is unavailable.
    public static func formatCompact(_ reading: SensorReading?, decimals: Bool = false) -> String {
        guard let reading else { return "–" }
        return formatValue(reading.value, kind: reading.kind, decimals: decimals)
    }

    public static func formatValue(_ value: Double, kind: SensorReading.Kind, decimals: Bool = false) -> String {
        switch kind {
        case .temperature:
            return Format.temperature(value, decimals: decimals ? 1 : 0, unit: false)
        case .power:
            if decimals { return String(format: "%.1f W", locale: Format.locale, value) }
            return Format.watts(value)
        case .fan:
            return "\(Int(value.rounded())) rpm"
        case .voltage:
            return String(format: decimals ? "%.2f V" : "%.1f V", locale: Format.locale, value)
        case .current:
            return String(format: decimals ? "%.2f A" : "%.1f A", locale: Format.locale, value)
        }
    }

    /// Detailed value formatting for sensor pickers (includes °C/°F unit and higher precision).
    public static func formatDetailed(_ reading: SensorReading) -> String {
        switch reading.kind {
        case .temperature: Format.temperature(reading.value, decimals: 1)
        case .voltage: String(format: "%.3f V", locale: Format.locale, reading.value)
        case .current: String(format: "%.3f A", locale: Format.locale, reading.value)
        case .power: String(format: "%.2f W", locale: Format.locale, reading.value)
        case .fan: String(localized: "\(Int(reading.value.rounded())) rpm")
        }
    }

    /// Normalized 0…1 level for by-level coloring, dots, and "only show when above" thresholds.
    public static func level(for reading: SensorReading, fans: [SensorStats.Fan] = []) -> Double {
        let raw: Double
        switch reading.kind {
        case .temperature:
            raw = (reading.value - 30) / 70
        case .power:
            raw = reading.value / 60
        case .fan:
            let ceiling = matchingFanMaxRPM(for: reading, in: fans) ?? 6000
            raw = reading.value / ceiling
        case .voltage:
            raw = reading.value / 24
        case .current:
            raw = reading.value / 10
        }
        return min(1, max(0, raw))
    }

    /// Optional fixed Y-axis ceiling for menu bar line/bar sparklines; nil auto-scales to peak.
    public static func seriesMax(for reading: SensorReading, fans: [SensorStats.Fan] = []) -> Double? {
        switch reading.kind {
        case .temperature: 110
        case .fan: matchingFanMaxRPM(for: reading, in: fans)
        case .power, .voltage, .current: nil
        }
    }

    private static func matchingFanMaxRPM(for reading: SensorReading, in fans: [SensorStats.Fan]) -> Double? {
        if let fan = fans.first(where: { $0.name == reading.name }), let maxRPM = fan.maxRPM, maxRPM > 0 {
            return maxRPM
        }
        // Fallback: SMC fan key `F<index>Ac`.
        if reading.id.count == 4, reading.id.hasPrefix("F"), reading.id.hasSuffix("Ac"),
           let idx = Int(String(reading.id.dropFirst().prefix(1))),
           fans.indices.contains(idx),
           let maxRPM = fans[idx].maxRPM, maxRPM > 0 {
            return maxRPM
        }
        return nil
    }

    /// Generates a compact default label for a sensor when the user has not set a custom label.
    public static func shortLabel(name: String?, id: String?) -> String {
        let raw = (name?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isEmpty ? nil : $0 }
            ?? (id?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isEmpty ? nil : $0 }
            ?? ""
        guard !raw.isEmpty else { return "" }

        let abbreviations: [(prefix: String, short: String)] = [
            ("CPU performance core ", "P-Core "),
            ("CPU efficiency core ", "E-Core "),
            ("GPU core ", "GPU "),
            ("CPU die ", "CPU "),
            ("SOC core ", "SOC "),
            ("Neural engine ", "ANE "),
            ("Image signal processor ", "ISP "),
            ("Power manager die ", "PMGR "),
            ("PMU device ", "PMU "),
        ]
        for rule in abbreviations where raw.hasPrefix(rule.prefix) {
            return rule.short + raw.dropFirst(rule.prefix.count)
        }
        switch raw {
        case "Ambient light": return "ALS"
        case "System total": return "SYS"
        case "Battery": return "BAT"
        case "CPU package total": return "CPU"
        case "CPU total": return "CPU"
        default: break
        }
        if raw.count <= 10 { return raw }
        return String(raw.prefix(10)).trimmingCharacters(in: .whitespaces)
    }

    /// Filters and groups live sensors for the Settings → Menu Bar picker.
    /// Groups by kind when showing all kinds, or by hardware group when narrowed to a single kind.
    public static func grouped(
        _ readings: [SensorReading],
        kind: SensorReading.Kind? = nil,
        query: String = "",
        includeUnnamed: Bool = false
    ) -> [SensorGroup] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let filtered = readings.filter { reading in
            if let kind, reading.kind != kind { return false }
            if !includeUnnamed && trimmed.isEmpty && reading.name == reading.id { return false }
            guard !trimmed.isEmpty else { return true }
            return reading.name.localizedCaseInsensitiveContains(trimmed)
                || reading.id.localizedCaseInsensitiveContains(trimmed)
                || reading.group.localizedCaseInsensitiveContains(trimmed)
                || kindTitle(reading.kind).localizedCaseInsensitiveContains(trimmed)
        }
        if kind != nil {
            let byGroup = Dictionary(grouping: filtered, by: \.group)
            return byGroup.keys.sorted().map { group in
                let sorted = (byGroup[group] ?? []).sorted {
                    $0.name.localizedStandardCompare($1.name) == .orderedAscending
                }
                return SensorGroup(id: "group:\(group)", title: group, readings: sorted)
            }
        }
        let byKind = Dictionary(grouping: filtered, by: \.kind)
        return kindOrder.compactMap { k in
            guard let list = byKind[k], !list.isEmpty else { return nil }
            let sorted = list.sorted { lhs, rhs in
                if lhs.group != rhs.group { return lhs.group < rhs.group }
                return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
            }
            return SensorGroup(id: "kind:\(k.rawValue)", title: kindTitle(k), readings: sorted)
        }
    }
}

/// Lightweight per-sensor ring buffer. Only stores history for sensor IDs currently tracked
/// in the menu bar so there is zero overhead when no single-sensor items are configured.
public struct SensorHistoryBuffer: Sendable {
    public let capacity: Int
    private var storage: [String: [Double]] = [:]

    public init(capacity: Int = 60) {
        self.capacity = max(1, capacity)
    }

    public mutating func record(_ readings: [SensorReading], tracking trackedIDs: Set<String>) {
        guard !trackedIDs.isEmpty else {
            if !storage.isEmpty { storage.removeAll() }
            return
        }
        prune(keeping: trackedIDs)
        for reading in readings where trackedIDs.contains(reading.id) {
            var values = storage[reading.id, default: []]
            values.append(reading.value)
            if values.count > capacity {
                values.removeFirst(values.count - capacity)
            }
            storage[reading.id] = values
        }
    }

    public mutating func prune(keeping trackedIDs: Set<String>) {
        if trackedIDs.isEmpty {
            if !storage.isEmpty { storage.removeAll() }
            return
        }
        for key in storage.keys where !trackedIDs.contains(key) {
            storage.removeValue(forKey: key)
        }
    }

    public func values(for sensorID: String?) -> [Double] {
        guard let sensorID, !sensorID.isEmpty else { return [] }
        return storage[sensorID] ?? []
    }

    public var trackedCount: Int { storage.count }
}
