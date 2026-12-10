import Foundation
import IOKit
import SQLite3

/// One daily snapshot in the long-term battery health ledger.
public struct BatteryLedgerEntry: Sendable, Identifiable, Hashable {
    /// Local calendar day in `YYYY-MM-DD` format (primary key in SQLite).
    public let dayKey: String
    /// Timestamp when this day's row was last updated.
    public let recordedAt: Date
    /// Full-charge capacity in mAh (`AppleRawMaxCapacity` / `FullChargeCapacity`).
    public let maxCapacityMAh: Int
    /// Factory design capacity in mAh.
    public let designCapacityMAh: Int
    /// Current health percentage (`0...100`).
    public let healthPercent: Double
    public let cycleCount: Int
    public let temperatureC: Double?

    public var id: String { dayKey }

    /// Start of the calendar day represented by `dayKey`, for plotting on date axes.
    public var dayDate: Date {
        BatteryLedger.date(forDayKey: dayKey) ?? recordedAt
    }

    public init(dayKey: String, recordedAt: Date = Date(), maxCapacityMAh: Int,
                designCapacityMAh: Int, healthPercent: Double, cycleCount: Int,
                temperatureC: Double? = nil) {
        self.dayKey = dayKey
        self.recordedAt = recordedAt
        self.maxCapacityMAh = maxCapacityMAh
        self.designCapacityMAh = designCapacityMAh
        self.healthPercent = healthPercent
        self.cycleCount = cycleCount
        self.temperatureC = temperatureC
    }
}

/// Change in battery health, capacity, and cycle count over a historical window.
public struct BatteryTrend: Sendable, Hashable {
    /// Target window in days (30, 90, or 365).
    public let windowDays: Int
    public let baselineDayKey: String
    /// Percentage-point delta (`current - baseline`; negative means wear).
    public let healthDeltaPercent: Double
    /// Full-charge capacity delta in mAh (`current - baseline`).
    public let capacityDeltaMAh: Int
    /// Cycle count delta (`current - baseline`).
    public let cyclesDelta: Int
    /// Actual calendar days between baseline and latest reading.
    public let spanDays: Int
}

/// Aggregated long-term battery health state, age, and trends.
public struct BatteryLedgerSummary: Sendable, Hashable {
    public let manufactureDate: Date?
    public let ageDays: Int?
    public let formattedAge: String?
    public let currentHealthPercent: Double?
    public let maxCapacityMAh: Int?
    public let designCapacityMAh: Int?
    public let cycleCount: Int?
    public let ratedCycleCount: Int?
    /// Daily snapshots, oldest first.
    public let entries: [BatteryLedgerEntry]
    public let change30d: BatteryTrend?
    public let change90d: BatteryTrend?
    public let change365d: BatteryTrend?

    public var daysRecorded: Int { entries.count }

    /// JSON-friendly payload for `aplus --json` and MCP tools.
    public var details: [String: Any] {
        func value(_ v: Any?) -> Any { v ?? NSNull() }
        func round(_ v: Double?, _ places: Double = 10) -> Any { v.map { ($0 * places).rounded() / places } ?? NSNull() }
        func trendObject(_ t: BatteryTrend?) -> Any {
            guard let t else { return NSNull() }
            return [
                "window_days": t.windowDays,
                "baseline_day": t.baselineDayKey,
                "span_days": t.spanDays,
                "health_delta_percent": (t.healthDeltaPercent * 100).rounded() / 100,
                "capacity_delta_mah": t.capacityDeltaMAh,
                "cycles_delta": t.cyclesDelta,
            ] as [String: Any]
        }
        return [
            "manufacture_date": value(manufactureDate.map { BatteryLedger.dayKey(for: $0, calendar: BatteryLedger.utcCalendar) }),
            "age_days": value(ageDays),
            "formatted_age": value(formattedAge),
            "health_percent": round(currentHealthPercent),
            "max_capacity_mah": value(maxCapacityMAh),
            "design_capacity_mah": value(designCapacityMAh),
            "cycle_count": value(cycleCount),
            "rated_cycle_count": value(ratedCycleCount),
            "days_recorded": daysRecorded,
            "first_day": value(entries.first?.dayKey),
            "latest_day": value(entries.last?.dayKey),
            "trends": [
                "30d": trendObject(change30d),
                "90d": trendObject(change90d),
                "365d": trendObject(change365d),
            ] as [String: Any],
            "entries": entries.map { e -> [String: Any] in
                [
                    "day": e.dayKey,
                    "max_capacity_mah": e.maxCapacityMAh,
                    "design_capacity_mah": e.designCapacityMAh,
                    "health_percent": (e.healthPercent * 10).rounded() / 10,
                    "cycle_count": e.cycleCount,
                    "temperature_c": round(e.temperatureC),
                ]
            },
        ]
    }
}

/// Long-term battery health reader, manufacture-date decoder, and trend analytics.
public enum BatteryLedger {
    static let utcCalendar: Calendar = {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0) ?? .gmt
        return cal
    }()

    /// Formats a date as a local `YYYY-MM-DD` ledger day key.
    public static func dayKey(for date: Date, calendar: Calendar = .current) -> String {
        let comps = calendar.dateComponents([.year, .month, .day], from: date)
        guard let y = comps.year, let m = comps.month, let d = comps.day else { return "" }
        return String(format: "%04d-%02d-%02d", y, m, d)
    }

    /// Parses a `YYYY-MM-DD` day key into start-of-day in `calendar`.
    public static func date(forDayKey key: String, calendar: Calendar = .current) -> Date? {
        let parts = key.split(separator: "-")
        guard parts.count == 3,
              let y = Int(parts[0]), let m = Int(parts[1]), let d = Int(parts[2]),
              (1990...2200).contains(y), (1...12).contains(m), (1...31).contains(d)
        else { return nil }
        var comps = DateComponents()
        comps.calendar = calendar
        comps.year = y
        comps.month = m
        comps.day = d
        guard let date = calendar.date(from: comps) else { return nil }
        let check = calendar.dateComponents([.year, .month, .day], from: date)
        guard check.year == y, check.month == m, check.day == d else { return nil }
        return date
    }

    /// Reads the battery manufacture date from IORegistry (`AppleSmartBattery` or child `AppleSmartBatteryPack`).
    /// Returns `nil` on desktop Macs or when the battery controller does not expose a manufacture date.
    public static func readManufactureDate() -> Date? {
        for serviceName in ["AppleSmartBattery", "AppleSmartBatteryPack"] {
            if let date = readManufactureDate(serviceName: serviceName) {
                return date
            }
        }
        return nil
    }

    private static func readManufactureDate(serviceName: String) -> Date? {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching(serviceName))
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }
        var props: Unmanaged<CFMutableDictionary>?
        guard IORegistryEntryCreateCFProperties(service, &props, kCFAllocatorDefault, 0) == KERN_SUCCESS,
              let dict = props?.takeRetainedValue() as? [String: Any]
        else { return nil }
        return decodeManufactureDate(from: dict)
    }

    /// Extracts and decodes `ManufactureDate` from an IORegistry property dictionary (top-level or nested in `BatteryData`).
    public static func decodeManufactureDate(from properties: [String: Any]) -> Date? {
        let batteryData = properties["BatteryData"] as? [String: Any]
        let candidates: [Any?] = [properties["ManufactureDate"], batteryData?["ManufactureDate"]]
        for candidate in candidates {
            if let number = candidate as? NSNumber {
                let raw = number.uint64Value
                if let date = decodeManufactureDate(raw) { return date }
            }
        }
        return nil
    }

    /// Decodes a raw `ManufactureDate` integer from IORegistry.
    ///
    /// Supports both formats Apple uses across Mac generations:
    /// 1. Classic 16-bit Smart Battery Specification bitfield (`raw <= 0xFFFF`):
    ///    `day = bits[0..4]`, `month = bits[5..8]`, `year = 1980 + bits[9..15]`.
    /// 2. Apple Silicon 48-bit little-endian ASCII `YYMMDD` (`raw > 0xFFFF`):
    ///    6 ASCII digit bytes in little-endian order where `year = 1992 + YY`.
    ///    For example, `62887786721331` (`0x393234303033`) decodes to `"300429"` -> `2022-04-29`.
    public static func decodeManufactureDate(_ raw: UInt64) -> Date? {
        guard raw > 0 else { return nil }
        let year: Int
        let month: Int
        let day: Int

        if raw <= 0xFFFF {
            day = Int(raw & 0x1F)
            month = Int((raw >> 5) & 0x0F)
            year = 1980 + Int((raw >> 9) & 0x7F)
        } else {
            // 48-bit little-endian ASCII YYMMDD; upper 16 bits must be zero.
            guard (raw >> 48) == 0 else { return nil }
            var digits: [Int] = []
            digits.reserveCapacity(6)
            for byteIndex in 0..<6 {
                let byte = UInt8((raw >> (byteIndex * 8)) & 0xFF)
                guard (0x30...0x39).contains(byte) else { return nil }
                digits.append(Int(byte - 0x30))
            }
            year = 1992 + digits[0] * 10 + digits[1]
            month = digits[2] * 10 + digits[3]
            day = digits[4] * 10 + digits[5]
        }

        guard (1990...2100).contains(year), (1...12).contains(month), (1...31).contains(day) else { return nil }
        var comps = DateComponents()
        comps.calendar = utcCalendar
        comps.timeZone = utcCalendar.timeZone
        comps.year = year
        comps.month = month
        comps.day = day
        guard let date = utcCalendar.date(from: comps) else { return nil }
        let verified = utcCalendar.dateComponents([.year, .month, .day], from: date)
        guard verified.year == year, verified.month == month, verified.day == day else { return nil }
        return date
    }

    /// Formats battery age cleanly (e.g. "4 years, 7 months" or "14 days").
    public static func formatAge(from manufactureDate: Date, to now: Date = Date(),
                                 locale: Locale? = Format.locale) -> String? {
        guard now >= manufactureDate else { return nil }
        var cal = Calendar(identifier: .gregorian)
        cal.locale = locale ?? Locale(identifier: "en_US_POSIX")
        let days = cal.dateComponents([.day], from: manufactureDate, to: now).day ?? 0
        if days == 0 { return String(localized: "Less than a day") }
        let formatter = DateComponentsFormatter()
        formatter.calendar = cal
        formatter.unitsStyle = .full
        formatter.maximumUnitCount = 2
        if days >= 365 {
            formatter.allowedUnits = [.year, .month]
        } else if days >= 30 {
            formatter.allowedUnits = [.month, .day]
        } else {
            formatter.allowedUnits = [.day]
        }
        return formatter.string(from: manufactureDate, to: now)
    }

    /// Builds a full analytics summary from persisted ledger entries and optional live `BatteryStats`.
    public static func summarize(entries: [BatteryLedgerEntry], current: BatteryStats? = nil,
                                 manufactureDate: Date? = nil, now: Date = Date(),
                                 calendar: Calendar = .current) -> BatteryLedgerSummary {
        let sorted = entries.sorted { $0.dayKey < $1.dayKey }
        let latestEntry = sorted.last

        let currentMax = current?.fullChargeCapacity ?? latestEntry?.maxCapacityMAh
        let currentDesign = current?.designCapacity ?? latestEntry?.designCapacityMAh
        let currentHealth: Double? = {
            if let h = current?.health { return h }
            if let full = currentMax, let design = currentDesign, design > 0 {
                return min(100, Double(full) / Double(design) * 100)
            }
            return latestEntry?.healthPercent
        }()
        let currentCycles = current?.cycleCount ?? latestEntry?.cycleCount
        let ratedCycles = current?.designCycleCount

        let ageDays: Int? = manufactureDate.flatMap { mfg in
            let d = utcCalendar.dateComponents([.day], from: mfg, to: now).day
            return d.map { max(0, $0) }
        }
        let formattedAge = manufactureDate.flatMap { formatAge(from: $0, to: now) }

        // Latest anchor for trend comparisons: use live stats for today if available, else newest stored row.
        let anchor: (date: Date, health: Double, maxMAh: Int, cycles: Int)? = {
            if let full = current?.fullChargeCapacity, let design = current?.designCapacity, full > 0, design > 0 {
                let h = current?.health ?? min(100, Double(full) / Double(design) * 100)
                let todayDate = date(forDayKey: dayKey(for: now, calendar: calendar), calendar: calendar) ?? now
                return (todayDate, h, full, current?.cycleCount ?? 0)
            }
            guard let last = latestEntry, let d = date(forDayKey: last.dayKey, calendar: calendar) else { return nil }
            return (d, last.healthPercent, last.maxCapacityMAh, last.cycleCount)
        }()

        func trend(windowDays: Int) -> BatteryTrend? {
            guard let anchor, sorted.count >= 2 else { return nil }
            let tolerance = max(3, windowDays / 10)
            let minSpan = max(1, windowDays - tolerance)
            let maxSpan = windowDays + max(15, windowDays / 2)

            var best: (entry: BatteryLedgerEntry, span: Int, error: Int)?
            for entry in sorted {
                guard let entryDate = date(forDayKey: entry.dayKey, calendar: calendar) else { continue }
                let span = calendar.dateComponents([.day], from: entryDate, to: anchor.date).day ?? 0
                guard span >= minSpan, span <= maxSpan else { continue }
                let error = abs(span - windowDays)
                if let currentBest = best {
                    if error < currentBest.error || (error == currentBest.error && span > currentBest.span) {
                        best = (entry, span, error)
                    }
                } else {
                    best = (entry, span, error)
                }
            }
            guard let match = best else { return nil }
            return BatteryTrend(
                windowDays: windowDays,
                baselineDayKey: match.entry.dayKey,
                healthDeltaPercent: anchor.health - match.entry.healthPercent,
                capacityDeltaMAh: anchor.maxMAh - match.entry.maxCapacityMAh,
                cyclesDelta: anchor.cycles - match.entry.cycleCount,
                spanDays: match.span
            )
        }

        return BatteryLedgerSummary(
            manufactureDate: manufactureDate,
            ageDays: ageDays,
            formattedAge: formattedAge,
            currentHealthPercent: currentHealth,
            maxCapacityMAh: currentMax,
            designCapacityMAh: currentDesign,
            cycleCount: currentCycles,
            ratedCycleCount: ratedCycles,
            entries: sorted,
            change30d: trend(windowDays: 30),
            change90d: trend(windowDays: 90),
            change365d: trend(windowDays: 365)
        )
    }
}

// MARK: - SQLite persistence (never pruned by 30-day history retention)

extension HistoryStore {
    func createBatteryLedgerTable() {
        exec("""
            CREATE TABLE IF NOT EXISTS battery_ledger (
                day_key TEXT PRIMARY KEY NOT NULL,
                ts INTEGER NOT NULL,
                max_capacity_mah INTEGER NOT NULL,
                design_capacity_mah INTEGER NOT NULL,
                health_percent REAL NOT NULL,
                cycle_count INTEGER NOT NULL,
                temperature_c REAL
            )
            """)
    }

    /// Upserts one daily battery health snapshot for the calendar day of `date`.
    /// Never pruned by `prune(olderThan:)`, so years of capacity history remain intact.
    public func recordBatteryLedger(_ battery: BatteryStats, at date: Date = Date(),
                                    calendar: Calendar = .current) {
        guard let full = battery.fullChargeCapacity, let design = battery.designCapacity,
              full > 0, design > 0 else { return }
        let health = battery.health ?? min(100, Double(full) / Double(design) * 100)
        let entry = BatteryLedgerEntry(
            dayKey: BatteryLedger.dayKey(for: date, calendar: calendar),
            recordedAt: date,
            maxCapacityMAh: full,
            designCapacityMAh: design,
            healthPercent: health,
            cycleCount: battery.cycleCount,
            temperatureC: battery.temperature
        )
        recordBatteryLedgerEntry(entry)
    }

    /// Upserts a specific daily ledger row (used by `recordBatteryLedger` and tests).
    public func recordBatteryLedgerEntry(_ entry: BatteryLedgerEntry) {
        guard !entry.dayKey.isEmpty, entry.maxCapacityMAh > 0, entry.designCapacityMAh > 0 else { return }
        queue.sync {
            let sql = """
                INSERT INTO battery_ledger (day_key, ts, max_capacity_mah, design_capacity_mah, health_percent, cycle_count, temperature_c)
                VALUES (?,?,?,?,?,?,?)
                ON CONFLICT(day_key) DO UPDATE SET
                    ts = excluded.ts,
                    max_capacity_mah = excluded.max_capacity_mah,
                    design_capacity_mah = excluded.design_capacity_mah,
                    health_percent = excluded.health_percent,
                    cycle_count = excluded.cycle_count,
                    temperature_c = COALESCE(excluded.temperature_c, battery_ledger.temperature_c)
                """
            var statement: OpaquePointer?
            guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else { return }
            defer { sqlite3_finalize(statement) }
            bindText(statement, 1, entry.dayKey)
            sqlite3_bind_int64(statement, 2, Int64(entry.recordedAt.timeIntervalSince1970))
            sqlite3_bind_int(statement, 3, Int32(entry.maxCapacityMAh))
            sqlite3_bind_int(statement, 4, Int32(entry.designCapacityMAh))
            sqlite3_bind_double(statement, 5, entry.healthPercent)
            sqlite3_bind_int(statement, 6, Int32(entry.cycleCount))
            if let temp = entry.temperatureC {
                sqlite3_bind_double(statement, 7, temp)
            } else {
                sqlite3_bind_null(statement, 7)
            }
            sqlite3_step(statement)
        }
    }

    /// All recorded daily battery health snapshots, oldest first.
    public func batteryLedgerEntries() -> [BatteryLedgerEntry] {
        queue.sync {
            query("""
                SELECT day_key, ts, max_capacity_mah, design_capacity_mah, health_percent, cycle_count, temperature_c
                FROM battery_ledger ORDER BY day_key ASC
                """) { s in
                BatteryLedgerEntry(
                    dayKey: Self.text(s, 0),
                    recordedAt: Date(timeIntervalSince1970: sqlite3_column_double(s, 1)),
                    maxCapacityMAh: Int(sqlite3_column_int(s, 2)),
                    designCapacityMAh: Int(sqlite3_column_int(s, 3)),
                    healthPercent: sqlite3_column_double(s, 4),
                    cycleCount: Int(sqlite3_column_int(s, 5)),
                    temperatureC: sqlite3_column_type(s, 6) == SQLITE_NULL ? nil : sqlite3_column_double(s, 6)
                )
            }
        }
    }

    /// Most recent daily battery health row, if any.
    public func latestBatteryLedgerEntry() -> BatteryLedgerEntry? {
        queue.sync {
            query("""
                SELECT day_key, ts, max_capacity_mah, design_capacity_mah, health_percent, cycle_count, temperature_c
                FROM battery_ledger ORDER BY day_key DESC LIMIT 1
                """) { s in
                BatteryLedgerEntry(
                    dayKey: Self.text(s, 0),
                    recordedAt: Date(timeIntervalSince1970: sqlite3_column_double(s, 1)),
                    maxCapacityMAh: Int(sqlite3_column_int(s, 2)),
                    designCapacityMAh: Int(sqlite3_column_int(s, 3)),
                    healthPercent: sqlite3_column_double(s, 4),
                    cycleCount: Int(sqlite3_column_int(s, 5)),
                    temperatureC: sqlite3_column_type(s, 6) == SQLITE_NULL ? nil : sqlite3_column_double(s, 6)
                )
            }.first
        }
    }
}
