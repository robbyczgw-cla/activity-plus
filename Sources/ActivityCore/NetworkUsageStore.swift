import CoreWLAN
import Darwin
import Foundation
import SQLite3
import SystemConfiguration

// MARK: - Models

/// Broad category for a network interface used in data usage attribution.
public enum NetworkUsageKind: String, Sendable, Hashable, Codable, CaseIterable {
    case wifi
    case ethernet
    case hotspot
    case vpn
    case other

    public var title: String {
        switch self {
        case .wifi: String(localized: "Wi-Fi")
        case .ethernet: String(localized: "Ethernet")
        case .hotspot: String(localized: "USB / Hotspot")
        case .vpn: String(localized: "VPN")
        case .other: String(localized: "Other")
        }
    }

    /// Tunnel traffic also crosses an underlying physical interface, so it is tracked per interface
    /// without double-counting physical totals.
    public var isTunnel: Bool { self == .vpn }
}

/// Raw 64-bit byte counters for a single interface at one point in time.
public struct NetworkInterfaceCounters: Sendable, Hashable {
    public let bytesIn: UInt64
    public let bytesOut: UInt64

    public init(bytesIn: UInt64, bytesOut: UInt64) {
        self.bytesIn = bytesIn
        self.bytesOut = bytesOut
    }
}

/// Resolved display name and kind for a BSD network interface (e.g. `en0` -> `Wi-Fi`, `.wifi`).
public struct NetworkInterfaceMetadata: Sendable, Hashable {
    public let id: String
    public let displayName: String
    public let kind: NetworkUsageKind

    public init(id: String, displayName: String, kind: NetworkUsageKind) {
        self.id = id
        self.displayName = displayName
        self.kind = kind
    }
}

/// Attributed byte delta on one interface over a single sampling interval.
public struct NetworkInterfaceDelta: Sendable, Hashable {
    public let interfaceID: String
    public let interfaceName: String
    public let kind: NetworkUsageKind
    /// Sanitized Wi-Fi SSID when available without prompting for Location; nil otherwise.
    public let ssid: String?
    public let bytesIn: UInt64
    public let bytesOut: UInt64
    public let activeSeconds: Double

    public var totalBytes: UInt64 { bytesIn &+ bytesOut }

    public init(interfaceID: String, interfaceName: String, kind: NetworkUsageKind,
                ssid: String?, bytesIn: UInt64, bytesOut: UInt64, activeSeconds: Double) {
        self.interfaceID = interfaceID
        self.interfaceName = interfaceName
        self.kind = kind
        self.ssid = ssid
        self.bytesIn = bytesIn
        self.bytesOut = bytesOut
        self.activeSeconds = activeSeconds
    }
}

/// Query window for network data usage summaries.
public enum NetworkUsageRange: String, CaseIterable, Identifiable, Sendable {
    case today = "today"
    case days7 = "7d"
    case days30 = "30d"

    public var id: String { rawValue }

    public var days: Int {
        switch self {
        case .today: 1
        case .days7: 7
        case .days30: 30
        }
    }

    public var title: String {
        switch self {
        case .today: String(localized: "Today")
        case .days7: String(localized: "7 days")
        case .days30: String(localized: "30 days")
        }
    }

    public init?(cliValue: String) {
        switch cliValue.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "today", "1d", "day": self = .today
        case "7d", "7", "week": self = .days7
        case "30d", "30", "month": self = .days30
        default: return nil
        }
    }
}

/// Aggregated usage for either one Wi-Fi network / fallback network bucket or one interface.
public struct NetworkUsageBucket: Sendable, Identifiable, Hashable {
    public let id: String
    public let name: String
    public let interfaceID: String?
    public let kind: NetworkUsageKind
    public let isSSID: Bool
    public let bytesIn: UInt64
    public let bytesOut: UInt64
    public let activeSeconds: Double

    public var totalBytes: UInt64 { bytesIn &+ bytesOut }

    /// Human-readable label: SSID directly when known, otherwise interface name with BSD id (e.g. "Wi-Fi (en0)").
    public var displayLabel: String {
        if isSSID { return name }
        if let interfaceID, !interfaceID.isEmpty, !name.localizedCaseInsensitiveContains(interfaceID) {
            return "\(name) (\(interfaceID))"
        }
        return name
    }

    public init(id: String, name: String, interfaceID: String?, kind: NetworkUsageKind,
                isSSID: Bool, bytesIn: UInt64, bytesOut: UInt64, activeSeconds: Double) {
        self.id = id
        self.name = name
        self.interfaceID = interfaceID
        self.kind = kind
        self.isSSID = isSSID
        self.bytesIn = bytesIn
        self.bytesOut = bytesOut
        self.activeSeconds = activeSeconds
    }
}

/// One calendar day's total network traffic for daily bar charts.
public struct NetworkUsageDay: Sendable, Identifiable, Hashable {
    public let dayKey: String
    public let date: Date
    public let bytesIn: UInt64
    public let bytesOut: UInt64

    public var totalBytes: UInt64 { bytesIn &+ bytesOut }
    public var id: String { dayKey }

    public init(dayKey: String, date: Date, bytesIn: UInt64, bytesOut: UInt64) {
        self.dayKey = dayKey
        self.date = date
        self.bytesIn = bytesIn
        self.bytesOut = bytesOut
    }
}

/// Complete usage report for a chosen range (Today / 7 days / 30 days).
public struct NetworkUsageReport: Sendable, Hashable {
    public let range: NetworkUsageRange
    public let totalBytesIn: UInt64
    public let totalBytesOut: UInt64
    public let vpnBytesIn: UInt64
    public let vpnBytesOut: UInt64
    public let byNetwork: [NetworkUsageBucket]
    public let byInterface: [NetworkUsageBucket]
    public let daily: [NetworkUsageDay]
    /// True when Wi-Fi traffic in this range had no SSID (e.g. Location permission not granted).
    public let hasUnattributedWiFi: Bool

    public var totalBytes: UInt64 { totalBytesIn &+ totalBytesOut }
    public var vpnTotalBytes: UInt64 { vpnBytesIn &+ vpnBytesOut }
    public var isEmpty: Bool { totalBytes == 0 && vpnTotalBytes == 0 }

    public init(range: NetworkUsageRange, totalBytesIn: UInt64 = 0, totalBytesOut: UInt64 = 0,
                vpnBytesIn: UInt64 = 0, vpnBytesOut: UInt64 = 0,
                byNetwork: [NetworkUsageBucket] = [], byInterface: [NetworkUsageBucket] = [],
                daily: [NetworkUsageDay] = [], hasUnattributedWiFi: Bool = false) {
        self.range = range
        self.totalBytesIn = totalBytesIn
        self.totalBytesOut = totalBytesOut
        self.vpnBytesIn = vpnBytesIn
        self.vpnBytesOut = vpnBytesOut
        self.byNetwork = byNetwork
        self.byInterface = byInterface
        self.daily = daily
        self.hasUnattributedWiFi = hasUnattributedWiFi
    }
}

// MARK: - Day keys (YYYY-MM-DD in local timezone)

public enum NetworkUsageDayKey {
    private static func gregorian(_ calendar: Calendar) -> Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = calendar.timeZone
        return cal
    }

    public static func string(for date: Date, calendar: Calendar = .current) -> String {
        let cal = gregorian(calendar)
        let c = cal.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 1970, c.month ?? 1, c.day ?? 1)
    }

    public static func date(from dayKey: String, calendar: Calendar = .current) -> Date? {
        let parts = dayKey.split(separator: "-")
        guard parts.count == 3,
              let year = Int(parts[0]), let month = Int(parts[1]), let day = Int(parts[2]) else { return nil }
        let cal = gregorian(calendar)
        return cal.date(from: DateComponents(year: year, month: month, day: day))
    }

    /// Ordered calendar days covering `range`, oldest first, ending on `referenceDate`'s day.
    public static func days(for range: NetworkUsageRange, referenceDate: Date = Date(), calendar: Calendar = .current) -> [(dayKey: String, date: Date)] {
        let cal = gregorian(calendar)
        let today = cal.startOfDay(for: referenceDate)
        let count = range.days
        return (0..<count).reversed().compactMap { offset in
            guard let date = cal.date(byAdding: .day, value: -offset, to: today) else { return nil }
            return (string(for: date, calendar: cal), date)
        }
    }

    /// Oldest `day_key` to retain when keeping `keepDays` calendar days (inclusive of today).
    public static func cutoffKey(keepDays: Int, referenceDate: Date = Date(), calendar: Calendar = .current) -> String {
        let cal = gregorian(calendar)
        let today = cal.startOfDay(for: referenceDate)
        let offset = max(0, keepDays - 1)
        let cutoff = cal.date(byAdding: .day, value: -offset, to: today) ?? today
        return string(for: cutoff, calendar: cal)
    }
}

// MARK: - Counter delta tracker

/// Pure per-interface byte-delta tracker that guards against boot baselines, new interfaces,
/// counter resets/rollovers, sleep gaps, and implausible kernel spikes.
public struct NetworkCounterTracker: Sendable {
    /// Gaps longer than this mean the Mac slept or sampling paused; re-baseline without counting.
    public static let maxSampleGap: TimeInterval = 120
    /// Upper sanity bound per interface (25 GB/s = 200 Gbps) so a corrupted counter never poisons totals.
    public static let maxBytesPerSecond: Double = 25_000_000_000

    private var previous: [String: NetworkInterfaceCounters]?
    private var previousDate: Date?

    public init() {}

    /// Computes safe byte deltas since the previous call and advances the baseline.
    public mutating func update(
        counters: [String: NetworkInterfaceCounters],
        at date: Date,
        interval: TimeInterval? = nil
    ) -> [String: NetworkInterfaceCounters] {
        defer {
            previous = counters
            previousDate = date
        }
        guard let prev = previous, let prevDate = previousDate else {
            return [:]
        }
        let dt = interval ?? date.timeIntervalSince(prevDate)
        guard dt > 0, dt <= Self.maxSampleGap else {
            return [:]
        }

        let maxPlausibleDelta = UInt64(min(Double(UInt64.max / 2), Self.maxBytesPerSecond * max(dt, 1)))
        var deltas: [String: NetworkInterfaceCounters] = [:]

        for (id, current) in counters {
            // Newly appeared interface: establish baseline only, never count its lifetime counters.
            guard let before = prev[id] else { continue }
            // Counter reset or wraparound: never subtract underflow or wrap to huge values.
            let rawIn: UInt64 = current.bytesIn >= before.bytesIn ? (current.bytesIn - before.bytesIn) : 0
            let rawOut: UInt64 = current.bytesOut >= before.bytesOut ? (current.bytesOut - before.bytesOut) : 0

            let safeIn = rawIn <= maxPlausibleDelta ? rawIn : 0
            let safeOut = rawOut <= maxPlausibleDelta ? rawOut : 0
            if safeIn > 0 || safeOut > 0 {
                deltas[id] = NetworkInterfaceCounters(bytesIn: safeIn, bytesOut: safeOut)
            }
        }
        return deltas
    }
}

// MARK: - Attribution helpers

public enum NetworkUsageAttribution {
    private static let redactedTokens: Set<String> = [
        "<redacted>", "redacted", "<unknown>", "<unknown ssid>", "(null)", "null"
    ]

    private static let ignoredPrefixes = [
        "lo", "awdl", "llw", "anpi", "ap", "gif", "stf", "XHC", "VHC",
        "pktap", "iptap", "feth", "vmenet", "vmnet", "bridge"
    ]

    /// Returns a clean SSID string, or nil when nil, blank, or redacted by macOS.
    public static func sanitizedSSID(_ raw: String?) -> String? {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else {
            return nil
        }
        if redactedTokens.contains(trimmed.lowercased()) { return nil }
        return trimmed
    }

    /// True for interfaces whose traffic represents real user/system network activity.
    public static func isTrackedInterface(_ interfaceID: String, flags: UInt32 = 0, isConfigured: Bool = false) -> Bool {
        guard !interfaceID.isEmpty else { return false }
        if flags & UInt32(IFF_LOOPBACK) != 0 { return false }
        if ignoredPrefixes.contains(where: { interfaceID.hasPrefix($0) }) { return false }
        if interfaceID.hasPrefix("en") || interfaceID.hasPrefix("pdp_ip")
            || interfaceID.hasPrefix("utun") || interfaceID.hasPrefix("ipsec") || interfaceID.hasPrefix("ppp") {
            return true
        }
        return isConfigured
    }

    public static func fallbackDisplayName(for interfaceID: String) -> String {
        if interfaceID == "en0" { return String(localized: "Wi-Fi") }
        if interfaceID.hasPrefix("pdp_ip") { return String(localized: "Cellular") }
        if interfaceID.hasPrefix("utun") || interfaceID.hasPrefix("ipsec") || interfaceID.hasPrefix("ppp") {
            return String(localized: "VPN")
        }
        if interfaceID.hasPrefix("en") { return String(localized: "Ethernet") }
        return interfaceID
    }

    public static func classify(
        interfaceID: String,
        displayName: String,
        scType: String? = nil,
        wifiInterfaceID: String? = nil
    ) -> NetworkUsageKind {
        let lower = displayName.lowercased()
        if interfaceID.hasPrefix("utun") || interfaceID.hasPrefix("ipsec") || interfaceID.hasPrefix("ppp")
            || lower.contains("vpn") || lower.contains("wireguard") || lower.contains("tailscale") {
            return .vpn
        }
        if interfaceID.hasPrefix("pdp_ip") || lower.contains("iphone") || lower.contains("ipad")
            || lower.contains("hotspot") || lower.contains("cellular") || lower.contains("wwan")
            || lower.contains("mobile") || lower.contains("tether") {
            return .hotspot
        }
        if interfaceID == wifiInterfaceID
            || scType == (kSCNetworkInterfaceTypeIEEE80211 as String)
            || lower == "wi-fi" || lower == "wifi" || lower.contains("wi-fi") || lower.contains("airport")
            || lower.contains("wlan") {     // German macOS; must win over the "lan" test below
            return .wifi
        }
        if scType == (kSCNetworkInterfaceTypeEthernet as String)
            || lower.contains("ethernet") || lower.contains("thunderbolt")
            || lower.contains("usb 10/100") || lower.contains("lan") {
            return .ethernet
        }
        return .other
    }

    public static func kind(from interfaceKind: NetworkInterfaceInfo.Kind) -> NetworkUsageKind {
        switch interfaceKind {
        case .wifi: .wifi
        case .ethernet: .ethernet
        case .cellular: .hotspot
        case .vpn: .vpn
        case .other: .other
        }
    }

    /// Combines raw interface byte deltas with metadata and passive Wi-Fi SSID.
    public static func attribute(
        deltas: [String: NetworkInterfaceCounters],
        metadata: [String: NetworkInterfaceMetadata],
        wifiInterfaceID: String?,
        rawSSID: String?,
        activeSeconds: Double
    ) -> [NetworkInterfaceDelta] {
        let cleanSSID = sanitizedSSID(rawSSID)
        let seconds = max(0, activeSeconds)
        return deltas.keys.sorted().compactMap { id in
            guard let delta = deltas[id], delta.bytesIn > 0 || delta.bytesOut > 0 else { return nil }
            let meta = metadata[id]
            let displayName: String
            let kind: NetworkUsageKind
            if let meta {
                displayName = meta.displayName
                kind = meta.kind
            } else {
                let fallback = fallbackDisplayName(for: id)
                displayName = fallback
                kind = classify(interfaceID: id, displayName: fallback, wifiInterfaceID: wifiInterfaceID)
            }
            let attributedSSID: String? = (kind == .wifi || id == wifiInterfaceID) ? cleanSSID : nil
            return NetworkInterfaceDelta(
                interfaceID: id,
                interfaceName: displayName,
                kind: kind,
                ssid: attributedSSID,
                bytesIn: delta.bytesIn,
                bytesOut: delta.bytesOut,
                activeSeconds: seconds
            )
        }
    }
}

// MARK: - Live per-interface sampler

/// Samples 64-bit per-interface byte counters via `sysctl(NET_RT_IFLIST2)` and attributes deltas
/// to interface metadata and passive Wi-Fi SSID without ever triggering a Location prompt.
public final class NetworkUsageSampler: @unchecked Sendable {
    private var tracker = NetworkCounterTracker()
    private var cachedMetadata: [String: NetworkInterfaceMetadata] = [:]
    private var cachedWifiInterfaceID: String?
    private var cachedSSID: String?
    private var metadataRefreshedAt: Date = .distantPast
    private let metadataRefreshInterval: TimeInterval = 30

    public init() {}

    public func sample(
        at date: Date = Date(),
        interval: TimeInterval,
        interfaces: [NetworkInterfaceInfo] = [],
        wifi: WiFiInfo? = nil,
        detailsUpdatedAt: Date? = nil
    ) -> [NetworkInterfaceDelta] {
        let rawCounters = Self.readInterfaceCounters()
        let deltas = tracker.update(counters: rawCounters, at: date, interval: interval > 0 ? interval : nil)
        guard !deltas.isEmpty else { return [] }

        let detailsFresh = detailsUpdatedAt.map { date.timeIntervalSince($0) < metadataRefreshInterval } ?? false
        if detailsFresh && !interfaces.isEmpty {
            for info in interfaces {
                let kind = NetworkUsageAttribution.classify(
                    interfaceID: info.id,
                    displayName: info.displayName,
                    wifiInterfaceID: cachedWifiInterfaceID
                )
                cachedMetadata[info.id] = NetworkInterfaceMetadata(id: info.id, displayName: info.displayName, kind: kind)
                if kind == .wifi { cachedWifiInterfaceID = info.id }
            }
            cachedSSID = NetworkUsageAttribution.sanitizedSSID(wifi?.ssid)
            metadataRefreshedAt = detailsUpdatedAt ?? date
        }

        let hasUnknownInterface = deltas.keys.contains { cachedMetadata[$0] == nil }
        if hasUnknownInterface || date.timeIntervalSince(metadataRefreshedAt) >= metadataRefreshInterval {
            refreshPassiveMetadata(at: date)
            for id in deltas.keys where cachedMetadata[id] == nil {
                let fallback = NetworkUsageAttribution.fallbackDisplayName(for: id)
                let kind = NetworkUsageAttribution.classify(
                    interfaceID: id, displayName: fallback, wifiInterfaceID: cachedWifiInterfaceID
                )
                cachedMetadata[id] = NetworkInterfaceMetadata(id: id, displayName: fallback, kind: kind)
            }
        }

        return NetworkUsageAttribution.attribute(
            deltas: deltas,
            metadata: cachedMetadata,
            wifiInterfaceID: cachedWifiInterfaceID,
            rawSSID: cachedSSID,
            activeSeconds: interval
        )
    }

    private func refreshPassiveMetadata(at date: Date) {
        // Passive read only: CWWiFiClient.interface()?.ssid() returns nil if Location is off, never prompts.
        let cwInterface = CWWiFiClient.shared().interface()
        let wifiBSD = cwInterface?.interfaceName
        cachedWifiInterfaceID = wifiBSD
        cachedSSID = NetworkUsageAttribution.sanitizedSSID(cwInterface?.ssid())

        let configured = (SCNetworkInterfaceCopyAll() as? [SCNetworkInterface]) ?? []
        var updated = cachedMetadata
        for iface in configured {
            guard let bsd = SCNetworkInterfaceGetBSDName(iface) as String? else { continue }
            let display = (SCNetworkInterfaceGetLocalizedDisplayName(iface) as String?)
                ?? NetworkUsageAttribution.fallbackDisplayName(for: bsd)
            let scType = SCNetworkInterfaceGetInterfaceType(iface) as String?
            let kind = NetworkUsageAttribution.classify(
                interfaceID: bsd,
                displayName: display,
                scType: scType,
                wifiInterfaceID: wifiBSD
            )
            updated[bsd] = NetworkInterfaceMetadata(id: bsd, displayName: display, kind: kind)
            if kind == .wifi && cachedWifiInterfaceID == nil {
                cachedWifiInterfaceID = bsd
            }
        }
        cachedMetadata = updated
        metadataRefreshedAt = date
    }

    /// Reads 64-bit byte counters for every tracked interface via `NET_RT_IFLIST2` (`if_msghdr2`).
    /// Unlike `getifaddrs` (32-bit counters that wrap at 4 GB), `if_data64` does not roll over.
    public static func readInterfaceCounters() -> [String: NetworkInterfaceCounters] {
        var mib: [Int32] = [CTL_NET, PF_ROUTE, 0, 0, NET_RT_IFLIST2, 0]
        var length = 0
        guard sysctl(&mib, 6, nil, &length, nil, 0) == 0, length > 0 else { return [:] }
        var buffer = [UInt8](repeating: 0, count: length)
        guard sysctl(&mib, 6, &buffer, &length, nil, 0) == 0 else { return [:] }

        var result: [String: NetworkInterfaceCounters] = [:]
        buffer.withUnsafeBytes { raw in
            var offset = 0
            while offset + MemoryLayout<if_msghdr>.size <= length {
                let header = raw.loadUnaligned(fromByteOffset: offset, as: if_msghdr.self)
                if Int32(header.ifm_type) == RTM_IFINFO2, offset + MemoryLayout<if_msghdr2>.size <= length {
                    let info = raw.loadUnaligned(fromByteOffset: offset, as: if_msghdr2.self)
                    var nameBuffer = [CChar](repeating: 0, count: Int(IF_NAMESIZE))
                    if if_indextoname(UInt32(info.ifm_index), &nameBuffer) != nil {
                        let name = String(cString: nameBuffer)
                        let flags = UInt32(bitPattern: info.ifm_flags)
                        if NetworkUsageAttribution.isTrackedInterface(name, flags: flags) {
                            result[name] = NetworkInterfaceCounters(
                                bytesIn: info.ifm_data.ifi_ibytes,
                                bytesOut: info.ifm_data.ifi_obytes
                            )
                        }
                    }
                }
                guard header.ifm_msglen > 0 else { break }
                offset += Int(header.ifm_msglen)
            }
        }
        return result
    }
}

// MARK: - In-memory write buffer (touched only on HistoryStore.queue)

struct NetworkUsageBuffer {
    struct Key: Hashable {
        let dayKey: String
        let interfaceID: String
        let ssid: String
    }

    struct Entry {
        var interfaceName: String
        var kind: NetworkUsageKind
        var bytesIn: UInt64
        var bytesOut: UInt64
        var activeSeconds: Double
    }

    var pending: [Key: Entry] = [:]
    var lastFlush: Date = .distantPast
    var activeDayKey: String?

    mutating func add(_ deltas: [NetworkInterfaceDelta], dayKey: String) {
        activeDayKey = dayKey
        for delta in deltas where delta.bytesIn > 0 || delta.bytesOut > 0 {
            let ssid = NetworkUsageAttribution.sanitizedSSID(delta.ssid) ?? ""
            let key = Key(dayKey: dayKey, interfaceID: delta.interfaceID, ssid: ssid)
            if var existing = pending[key] {
                existing.interfaceName = delta.interfaceName
                existing.kind = delta.kind
                existing.bytesIn &+= delta.bytesIn
                existing.bytesOut &+= delta.bytesOut
                existing.activeSeconds += max(0, delta.activeSeconds)
                pending[key] = existing
            } else {
                pending[key] = Entry(
                    interfaceName: delta.interfaceName,
                    kind: delta.kind,
                    bytesIn: delta.bytesIn,
                    bytesOut: delta.bytesOut,
                    activeSeconds: max(0, delta.activeSeconds)
                )
            }
        }
    }
}

// MARK: - HistoryStore SQLite persistence & queries

extension HistoryStore {
    /// Daily summaries are compact (a few rows per day), so 90 days are retained.
    public static let defaultNetworkUsageRetentionDays = 90

    func createNetworkUsageTable() {
        exec("""
            CREATE TABLE IF NOT EXISTS network_usage_daily (
                day_key TEXT NOT NULL,
                interface_id TEXT NOT NULL,
                interface_name TEXT NOT NULL,
                interface_kind TEXT NOT NULL,
                ssid TEXT NOT NULL DEFAULT '',
                bytes_in INTEGER NOT NULL DEFAULT 0,
                bytes_out INTEGER NOT NULL DEFAULT 0,
                active_seconds REAL NOT NULL DEFAULT 0,
                PRIMARY KEY (day_key, interface_id, ssid))
            """)
        exec("CREATE INDEX IF NOT EXISTS network_usage_daily_day ON network_usage_daily(day_key)")
    }

    /// Called on `queue` from `HistoryStore.record(_:)`.
    func recordNetworkUsage(_ snapshot: SystemSnapshot) {
        guard !snapshot.networkUsageDeltas.isEmpty else { return }
        addNetworkUsageOnQueue(snapshot.networkUsageDeltas, at: snapshot.date, calendar: .current)
    }

    /// Public entry point for recording interface deltas (e.g. tests or custom callers).
    public func recordNetworkUsage(_ deltas: [NetworkInterfaceDelta], at date: Date = Date(), calendar: Calendar = .current) {
        guard !deltas.isEmpty else { return }
        queue.async { [self] in
            addNetworkUsageOnQueue(deltas, at: date, calendar: calendar)
        }
    }

    private func addNetworkUsageOnQueue(_ deltas: [NetworkInterfaceDelta], at date: Date, calendar: Calendar) {
        let dayKey = NetworkUsageDayKey.string(for: date, calendar: calendar)
        if let active = networkUsage.activeDayKey, active != dayKey, !networkUsage.pending.isEmpty {
            flushNetworkUsage()
        }
        networkUsage.add(deltas, dayKey: dayKey)
        if networkUsage.lastFlush == .distantPast {
            networkUsage.lastFlush = date
        } else if abs(date.timeIntervalSince(networkUsage.lastFlush)) >= 60 {
            flushNetworkUsage()
            networkUsage.lastFlush = date
        }
    }

    /// Persists buffered daily network usage rows to SQLite. Must be called on `queue`.
    func flushNetworkUsage() {
        guard !networkUsage.pending.isEmpty else { return }
        exec("BEGIN")
        let sql = """
            INSERT INTO network_usage_daily
                (day_key, interface_id, interface_name, interface_kind, ssid, bytes_in, bytes_out, active_seconds)
            VALUES (?,?,?,?,?,?,?,?)
            ON CONFLICT(day_key, interface_id, ssid) DO UPDATE SET
                interface_name = excluded.interface_name,
                interface_kind = excluded.interface_kind,
                bytes_in = bytes_in + excluded.bytes_in,
                bytes_out = bytes_out + excluded.bytes_out,
                active_seconds = active_seconds + excluded.active_seconds
            """
        var statement: OpaquePointer?
        if sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK, let statement {
            for (key, entry) in networkUsage.pending {
                sqlite3_reset(statement)
                bindText(statement, 1, key.dayKey)
                bindText(statement, 2, key.interfaceID)
                bindText(statement, 3, entry.interfaceName)
                bindText(statement, 4, entry.kind.rawValue)
                bindText(statement, 5, key.ssid)
                sqlite3_bind_int64(statement, 6, Int64(clamping: entry.bytesIn))
                sqlite3_bind_int64(statement, 7, Int64(clamping: entry.bytesOut))
                sqlite3_bind_double(statement, 8, entry.activeSeconds)
                sqlite3_step(statement)
            }
            sqlite3_finalize(statement)
        }
        exec("COMMIT")
        networkUsage.pending = [:]
    }

    /// Removes daily usage summaries older than `keepDays` (must be called on `queue`).
    func pruneNetworkUsageOnQueue(keepDays: Int = HistoryStore.defaultNetworkUsageRetentionDays,
                                  referenceDate: Date = Date(),
                                  calendar: Calendar = .current) {
        let cutoff = NetworkUsageDayKey.cutoffKey(keepDays: max(1, keepDays), referenceDate: referenceDate, calendar: calendar)
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, "DELETE FROM network_usage_daily WHERE day_key < ?", -1, &statement, nil) == SQLITE_OK,
              let statement else { return }
        defer { sqlite3_finalize(statement) }
        bindText(statement, 1, cutoff)
        sqlite3_step(statement)
    }

    /// Synchronously prunes daily network usage rows older than `keepDays` calendar days.
    public func pruneNetworkUsage(keepDays: Int = HistoryStore.defaultNetworkUsageRetentionDays,
                                  referenceDate: Date = Date(),
                                  calendar: Calendar = .current) {
        queue.sync {
            flushNetworkUsage()
            pruneNetworkUsageOnQueue(keepDays: keepDays, referenceDate: referenceDate, calendar: calendar)
        }
    }

    /// Queries totals, per-network (SSID / interface fallback), per-interface, and daily bar-chart points.
    public func networkUsage(
        _ range: NetworkUsageRange,
        referenceDate: Date = Date(),
        calendar: Calendar = .current
    ) -> NetworkUsageReport {
        queue.sync {
            let dayList = NetworkUsageDayKey.days(for: range, referenceDate: referenceDate, calendar: calendar)
            guard let startKey = dayList.first?.dayKey, let endKey = dayList.last?.dayKey else {
                return NetworkUsageReport(range: range)
            }

            struct DailyRow {
                let dayKey: String
                let interfaceID: String
                let interfaceName: String
                let kind: NetworkUsageKind
                let ssid: String
                var bytesIn: UInt64
                var bytesOut: UInt64
                var activeSeconds: Double
            }

            var merged: [NetworkUsageBuffer.Key: DailyRow] = [:]

            var statement: OpaquePointer?
            let sql = """
                SELECT day_key, interface_id, interface_name, interface_kind, ssid, bytes_in, bytes_out, active_seconds
                FROM network_usage_daily
                WHERE day_key >= ? AND day_key <= ?
                ORDER BY day_key ASC
                """
            if sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK, let statement {
                defer { sqlite3_finalize(statement) }
                bindText(statement, 1, startKey)
                bindText(statement, 2, endKey)
                while sqlite3_step(statement) == SQLITE_ROW {
                    let dayKey = Self.text(statement, 0)
                    let interfaceID = Self.text(statement, 1)
                    let interfaceName = Self.text(statement, 2)
                    var kind = NetworkUsageKind(rawValue: Self.text(statement, 3)) ?? .other
                    // Up to 0.6 the German "WLAN" was stored as Ethernet.
                    if kind == .ethernet, interfaceName.lowercased().contains("wlan") { kind = .wifi }
                    let ssid = NetworkUsageAttribution.sanitizedSSID(Self.text(statement, 4)) ?? ""
                    let bytesIn = UInt64(max(0, sqlite3_column_int64(statement, 5)))
                    let bytesOut = UInt64(max(0, sqlite3_column_int64(statement, 6)))
                    let activeSeconds = max(0, sqlite3_column_double(statement, 7))
                    let key = NetworkUsageBuffer.Key(dayKey: dayKey, interfaceID: interfaceID, ssid: ssid)
                    merged[key] = DailyRow(
                        dayKey: dayKey, interfaceID: interfaceID, interfaceName: interfaceName,
                        kind: kind, ssid: ssid, bytesIn: bytesIn, bytesOut: bytesOut, activeSeconds: activeSeconds
                    )
                }
            }

            // Include buffered bytes that have not been flushed to SQLite yet.
            for (key, entry) in networkUsage.pending where key.dayKey >= startKey && key.dayKey <= endKey {
                if var existing = merged[key] {
                    existing.bytesIn &+= entry.bytesIn
                    existing.bytesOut &+= entry.bytesOut
                    existing.activeSeconds += entry.activeSeconds
                    merged[key] = existing
                } else {
                    merged[key] = DailyRow(
                        dayKey: key.dayKey, interfaceID: key.interfaceID, interfaceName: entry.interfaceName,
                        kind: entry.kind, ssid: key.ssid,
                        bytesIn: entry.bytesIn, bytesOut: entry.bytesOut, activeSeconds: entry.activeSeconds
                    )
                }
            }

            let rows = Array(merged.values)
            let physicalRows = rows.filter { !$0.kind.isTunnel }
            let vpnRows = rows.filter { $0.kind.isTunnel }
            let hasPhysical = physicalRows.contains { $0.bytesIn > 0 || $0.bytesOut > 0 }
            // Avoid double-counting VPN traffic when underlying physical interface rows exist.
            let primaryRows = hasPhysical ? physicalRows : rows

            var totalIn: UInt64 = 0
            var totalOut: UInt64 = 0
            var dailyMap: [String: (inBytes: UInt64, outBytes: UInt64)] = [:]
            for row in primaryRows {
                totalIn &+= row.bytesIn
                totalOut &+= row.bytesOut
                var day = dailyMap[row.dayKey] ?? (0, 0)
                day.inBytes &+= row.bytesIn
                day.outBytes &+= row.bytesOut
                dailyMap[row.dayKey] = day
            }

            var vpnIn: UInt64 = 0
            var vpnOut: UInt64 = 0
            for row in vpnRows {
                vpnIn &+= row.bytesIn
                vpnOut &+= row.bytesOut
            }

            // Breakdown by Network / SSID (SSID when available, else interface display name).
            struct BucketAcc {
                let id: String
                var name: String
                var interfaceID: String?
                var kind: NetworkUsageKind
                let isSSID: Bool
                var bytesIn: UInt64
                var bytesOut: UInt64
                var activeSeconds: Double
            }

            var networkBuckets: [String: BucketAcc] = [:]
            var hasUnattributedWiFi = false
            for row in primaryRows where row.bytesIn > 0 || row.bytesOut > 0 {
                let isSSID = !row.ssid.isEmpty
                if row.kind == .wifi && !isSSID { hasUnattributedWiFi = true }
                let bucketID = isSSID ? "ssid:\(row.ssid)" : "iface:\(row.interfaceID)"
                let name = isSSID ? row.ssid : (row.interfaceName.isEmpty ? NetworkUsageAttribution.fallbackDisplayName(for: row.interfaceID) : row.interfaceName)
                if var existing = networkBuckets[bucketID] {
                    existing.bytesIn &+= row.bytesIn
                    existing.bytesOut &+= row.bytesOut
                    existing.activeSeconds += row.activeSeconds
                    if existing.interfaceID != row.interfaceID { existing.interfaceID = nil }
                    networkBuckets[bucketID] = existing
                } else {
                    networkBuckets[bucketID] = BucketAcc(
                        id: bucketID, name: name, interfaceID: row.interfaceID,
                        kind: isSSID ? .wifi : row.kind, isSSID: isSSID,
                        bytesIn: row.bytesIn, bytesOut: row.bytesOut, activeSeconds: row.activeSeconds
                    )
                }
            }

            // Breakdown by Interface (all interfaces, including VPN tunnels).
            var interfaceBuckets: [String: BucketAcc] = [:]
            for row in rows where row.bytesIn > 0 || row.bytesOut > 0 {
                let bucketID = "iface:\(row.interfaceID)"
                let name = row.interfaceName.isEmpty ? NetworkUsageAttribution.fallbackDisplayName(for: row.interfaceID) : row.interfaceName
                if var existing = interfaceBuckets[bucketID] {
                    existing.bytesIn &+= row.bytesIn
                    existing.bytesOut &+= row.bytesOut
                    existing.activeSeconds += row.activeSeconds
                    interfaceBuckets[bucketID] = existing
                } else {
                    interfaceBuckets[bucketID] = BucketAcc(
                        id: bucketID, name: name, interfaceID: row.interfaceID,
                        kind: row.kind, isSSID: false,
                        bytesIn: row.bytesIn, bytesOut: row.bytesOut, activeSeconds: row.activeSeconds
                    )
                }
            }

            let byNetwork = networkBuckets.values.map {
                NetworkUsageBucket(
                    id: $0.id, name: $0.name, interfaceID: $0.interfaceID, kind: $0.kind,
                    isSSID: $0.isSSID, bytesIn: $0.bytesIn, bytesOut: $0.bytesOut, activeSeconds: $0.activeSeconds
                )
            }.sorted { a, b in
                a.totalBytes != b.totalBytes ? a.totalBytes > b.totalBytes : a.displayLabel < b.displayLabel
            }

            let byInterface = interfaceBuckets.values.map {
                NetworkUsageBucket(
                    id: $0.id, name: $0.name, interfaceID: $0.interfaceID, kind: $0.kind,
                    isSSID: false, bytesIn: $0.bytesIn, bytesOut: $0.bytesOut, activeSeconds: $0.activeSeconds
                )
            }.sorted { a, b in
                a.totalBytes != b.totalBytes ? a.totalBytes > b.totalBytes : a.displayLabel < b.displayLabel
            }

            let daily = dayList.map { item in
                let totals = dailyMap[item.dayKey] ?? (0, 0)
                return NetworkUsageDay(dayKey: item.dayKey, date: item.date, bytesIn: totals.inBytes, bytesOut: totals.outBytes)
            }

            return NetworkUsageReport(
                range: range,
                totalBytesIn: totalIn,
                totalBytesOut: totalOut,
                vpnBytesIn: vpnIn,
                vpnBytesOut: vpnOut,
                byNetwork: byNetwork,
                byInterface: byInterface,
                daily: daily,
                hasUnattributedWiFi: hasUnattributedWiFi
            )
        }
    }
}
