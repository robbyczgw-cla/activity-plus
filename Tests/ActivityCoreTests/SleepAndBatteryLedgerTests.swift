import Foundation
import Testing
@testable import ActivityCore

@Suite("Live sleep assertions")
struct SleepAssertionsTests {
    private let sampleOutput = """
        2026-12-10 12:31:05 +0100
        Assertion status system-wide:
           BackgroundTask                 1
           ApplePushServiceTask           0
           UserIsActive                   1
           PreventUserIdleDisplaySleep    1
           SoftwareUpdateTask             0
           PreventSystemSleep             0
           PreventSystemSleepSecurityIndicator 0
           ExternalMedia                  1
           PreventUserIdleSystemSleep     1
           NetworkClientActive            0
        Listed by owning process:
           pid 5056(Video Player Helper (Renderer)): [0x00017b8b000189d2] 01:15:30 PreventUserIdleDisplaySleep named: "Video Playback"
           pid 5057(Video Player): [0x00017b8b000189d3] 00:10:00 NoIdleSleepAssertion named: "Audio Stream"
           pid 355(powerd): [0x0001930300019324] 00:37:29 PreventUserIdleSystemSleep named: "Powerd - Prevent sleep while display is on"
           pid 355(powerd): [0x000000280008824a] 124:05:12 ExternalMedia named: "com.apple.powermanagement.externalmediamounted"
           pid 413(WindowServer): [0x000184fd000990f0] 00:00:00 UserIsActive named: "HID activity"
        \tTimeout will fire in 600 secs Action=TimeoutActionRelease
           pid 900(backupd): [0x0001999900010001] 00:04:10 BackgroundTask named: "Time Machine backup"
        Kernel Assertions: 0x100=MAGICWAKE
           id=583  level=255 0x100=MAGICWAKE creat=06.12.26, 13:14  mod=08.12.26, 10:04 description=en0 owner=IOSkywalkNetworkBSDClient
        """

    @Test func parsesFlagsBlockersBackgroundAndTimeouts() throws {
        let snapshot = SleepAssertions.parse(sampleOutput)
        #expect(snapshot.flags["PreventUserIdleDisplaySleep"] == 1)
        #expect(snapshot.flags["PreventUserIdleSystemSleep"] == 1)
        #expect(snapshot.flags["PreventSystemSleep"] == 0)
        #expect(snapshot.flags["ExternalMedia"] == 1)
        #expect(snapshot.activeFlags == ["BackgroundTask", "ExternalMedia", "PreventUserIdleDisplaySleep", "PreventUserIdleSystemSleep", "UserIsActive"])

        #expect(snapshot.isPreventingSleep)
        #expect(snapshot.isPreventingDisplaySleep)
        #expect(snapshot.isPreventingSystemSleep)
        #expect(snapshot.assertions.count == 6)

        #expect(snapshot.displaySleepBlockers.count == 1)
        let display = try #require(snapshot.displaySleepBlockers.first)
        #expect(display.pid == 5056)
        #expect(display.processName == "Video Player Helper (Renderer)")
        #expect(display.assertionType == "PreventUserIdleDisplaySleep")
        #expect(display.assertionName == "Video Playback")
        #expect(display.durationSeconds == 4530)
        #expect(display.isBlocker)

        #expect(snapshot.systemSleepBlockers.count == 2)
        // Sorted longest duration first within category.
        #expect(snapshot.systemSleepBlockers[0].pid == 355)
        #expect(snapshot.systemSleepBlockers[0].durationSeconds == 2249)
        #expect(snapshot.systemSleepBlockers[1].pid == 5057)
        #expect(snapshot.systemSleepBlockers[1].durationSeconds == 600)

        // Benign background assertions are kept separate from blockers.
        #expect(snapshot.backgroundAssertions.count == 3)
        let extMedia = try #require(snapshot.backgroundAssertions.first { $0.assertionType == "ExternalMedia" })
        #expect(extMedia.durationSeconds == 124 * 3600 + 5 * 60 + 12)
        let userActive = try #require(snapshot.backgroundAssertions.first { $0.assertionType == "UserIsActive" })
        #expect(userActive.timeoutSeconds == 600)
        #expect(!userActive.isBlocker)

        // Display blockers come before system blockers in combined sleepBlockers.
        #expect(snapshot.sleepBlockers.map(\.pid) == [5056, 355, 5057])
        #expect(JSONSerialization.isValidJSONObject(snapshot.details))
    }

    @Test func resolvesAndGroupsMultipleHelperProcessesUnderOneApp() throws {
        let snapshot = SleepAssertions.parse(sampleOutput) { pid, name in
            if pid == 5056 || pid == 5057 { return "Video Player" }
            return name
        }
        let groups = snapshot.groupedBlockers
        #expect(groups.count == 2)
        let appGroup = try #require(groups.first)
        #expect(appGroup.appName == "Video Player")
        #expect(appGroup.category == .displaySleep)
        #expect(appGroup.assertions.count == 2)
        #expect(appGroup.longestDuration == 4530)
    }

    @Test func emptyAndIdleOutputReportsNoBlockers() {
        let idle = """
            2026-12-10 12:31:05 +0100
            Assertion status system-wide:
               BackgroundTask                 0
               UserIsActive                   1
               PreventUserIdleDisplaySleep    0
               PreventSystemSleep             0
               PreventUserIdleSystemSleep     0
               NetworkClientActive            0
            Listed by owning process:
               pid 413(WindowServer): [0x000184fd000990f0] 00:00:05 UserIsActive named: "HID"
            """
        let snapshot = SleepAssertions.parse(idle)
        #expect(!snapshot.isPreventingSleep)
        #expect(!snapshot.isPreventingDisplaySleep)
        #expect(!snapshot.isPreventingSystemSleep)
        #expect(snapshot.sleepBlockers.isEmpty)
        #expect(snapshot.backgroundAssertions.count == 1)

        let blank = SleepAssertions.parse("")
        #expect(!blank.isPreventingSleep)
        #expect(blank.assertions.isEmpty)
        #expect(blank.flags.isEmpty)
    }

    @Test func parsesDurationsAndOptionalNames() throws {
        #expect(SleepAssertions.parseDuration("00:00:00") == 0)
        #expect(SleepAssertions.parseDuration("09:33:54") == TimeInterval(9 * 3600 + 33 * 60 + 54))
        #expect(SleepAssertions.parseDuration("120:05:01") == TimeInterval(120 * 3600 + 5 * 60 + 1))
        #expect(SleepAssertions.parseDuration("00:60:00") == nil)
        #expect(SleepAssertions.parseDuration("invalid") == nil)

        let minimal = """
            Listed by owning process:
               pid 100(caffeinate): [0x01] 00:01:00 PreventSystemSleep
               pid 101(downloader): [0x02] 00:02:00 NetworkClientActive named: ""
            """
        let parsed = SleepAssertions.parse(minimal)
        #expect(parsed.sleepBlockers.count == 2)
        #expect(parsed.sleepBlockers.first { $0.pid == 100 }?.assertionName == "")
        #expect(parsed.sleepBlockers.first { $0.pid == 101 }?.category == .systemSleep)
    }
}

@Suite("Long-term battery health ledger")
struct BatteryLedgerTests {
    private var utc: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        return cal
    }

    private func date(_ year: Int, _ month: Int, _ day: Int) -> Date {
        utc.date(from: DateComponents(year: year, month: month, day: day, hour: 12))!
    }

    @Test func decodesClassic16BitSBSManufactureDate() throws {
        // 2020-07-15: ((2020 - 1980) << 9) | (7 << 5) | 15
        let raw2020 = UInt64(((2020 - 1980) << 9) | (7 << 5) | 15)
        let decoded = try #require(BatteryLedger.decodeManufactureDate(raw2020))
        let comps = utc.dateComponents([.year, .month, .day], from: decoded)
        #expect(comps.year == 2020 && comps.month == 7 && comps.day == 15)

        // 2024-12-31
        let raw2024 = UInt64(((2024 - 1980) << 9) | (12 << 5) | 31)
        let decoded2024 = try #require(BatteryLedger.decodeManufactureDate(raw2024))
        let comps2024 = utc.dateComponents([.year, .month, .day], from: decoded2024)
        #expect(comps2024.year == 2024 && comps2024.month == 12 && comps2024.day == 31)

        // Invalid bitfields: zero, month 13, Feb 30
        #expect(BatteryLedger.decodeManufactureDate(0) == nil)
        #expect(BatteryLedger.decodeManufactureDate(UInt64((40 << 9) | (13 << 5) | 1)) == nil)
        #expect(BatteryLedger.decodeManufactureDate(UInt64((43 << 9) | (2 << 5) | 30)) == nil)
    }

    @Test func decodesAppleSilicon48BitASCIIManufactureDate() throws {
        // 62887786721331 = 0x393234303033 -> LE ASCII "300429" -> 1992+30 = 2022-04-29
        let d1 = try #require(BatteryLedger.decodeManufactureDate(62887786721331))
        let c1 = utc.dateComponents([.year, .month, .day], from: d1)
        #expect(c1.year == 2022 && c1.month == 4 && c1.day == 29)

        // 54083103764787 = 0x313034303133 -> LE ASCII "310401" -> 1992+31 = 2023-04-01
        let d2 = try #require(BatteryLedger.decodeManufactureDate(54083103764787))
        let c2 = utc.dateComponents([.year, .month, .day], from: d2)
        #expect(c2.year == 2023 && c2.month == 4 && c2.day == 1)

        // Non-ASCII byte or upper bits set must fail cleanly
        #expect(BatteryLedger.decodeManufactureDate(0x0041_3234_3030_33) == nil)
        #expect(BatteryLedger.decodeManufactureDate(0x0100_3932_3430_3033) == nil)

        // Extraction from both top-level and nested BatteryData dictionaries
        #expect(BatteryLedger.decodeManufactureDate(from: ["BatteryData": ["ManufactureDate": NSNumber(value: 62887786721331 as UInt64)]]) == d1)
        #expect(BatteryLedger.decodeManufactureDate(from: ["ManufactureDate": NSNumber(value: 54083103764787 as UInt64)]) == d2)
        #expect(BatteryLedger.decodeManufactureDate(from: [:]) == nil)
    }

    @Test func persistsDailyLedgerDedupesAndSurvives30DayPrune() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("battery-ledger-test-\(UUID()).sqlite")
        defer {
            for suffix in ["", "-wal", "-shm"] { try? FileManager.default.removeItem(atPath: url.path + suffix) }
        }

        let store = HistoryStore(url: url)

        // Two readings on the same day should collapse into a single row with latest values
        // while preserving an earlier temperature when a later update has nil temperature.
        var morning = BatteryStats()
        morning.fullChargeCapacity = 5100
        morning.designCapacity = 6000
        morning.health = 85.0
        morning.cycleCount = 200
        morning.temperature = 31.2
        store.recordBatteryLedger(morning, at: date(2026, 12, 10), calendar: utc)

        var evening = morning
        evening.fullChargeCapacity = 5080
        evening.health = 84.67
        evening.cycleCount = 201
        evening.temperature = nil
        store.recordBatteryLedger(evening, at: date(2026, 12, 10).addingTimeInterval(3600 * 6), calendar: utc)

        // Also store a historical row from > 1 year ago.
        store.recordBatteryLedgerEntry(BatteryLedgerEntry(
            dayKey: "2025-10-01", recordedAt: date(2025, 10, 1),
            maxCapacityMAh: 5460, designCapacityMAh: 6000, healthPercent: 91.0, cycleCount: 95, temperatureC: 29.0
        ))

        // Invalid reading (missing capacities) must be ignored.
        store.recordBatteryLedger(BatteryStats(), at: date(2026, 12, 11), calendar: utc)

        // Running 30-day history pruning must NOT erase old battery_ledger entries.
        store.prune(olderThan: 30)
        // Wait for async prune on store.queue via a sync read on reopened/same store.
        let entries = store.batteryLedgerEntries()
        #expect(entries.count == 2)
        #expect(entries[0].dayKey == "2025-10-01")
        #expect(entries[0].maxCapacityMAh == 5460)
        #expect(entries[1].dayKey == "2026-12-10")
        #expect(entries[1].maxCapacityMAh == 5080)
        #expect(entries[1].cycleCount == 201)
        #expect(entries[1].temperatureC == 31.2)

        // Verify persistence across reopen.
        let reopened = HistoryStore(url: url)
        #expect(reopened.batteryLedgerEntries().count == 2)
        #expect(reopened.latestBatteryLedgerEntry()?.dayKey == "2026-12-10")
    }

    @Test func computes30d90d365dTrendsAndAge() throws {
        let now = date(2026, 12, 10)
        let mfg = date(2022, 4, 29)
        let entries = [
            BatteryLedgerEntry(dayKey: "2025-12-10", recordedAt: date(2025, 12, 10), maxCapacityMAh: 5520, designCapacityMAh: 6000, healthPercent: 92.0, cycleCount: 120),
            BatteryLedgerEntry(dayKey: "2026-09-11", recordedAt: date(2026, 9, 11), maxCapacityMAh: 5280, designCapacityMAh: 6000, healthPercent: 88.0, cycleCount: 210),
            BatteryLedgerEntry(dayKey: "2026-11-10", recordedAt: date(2026, 11, 10), maxCapacityMAh: 5160, designCapacityMAh: 6000, healthPercent: 86.0, cycleCount: 255),
            BatteryLedgerEntry(dayKey: "2026-12-10", recordedAt: now, maxCapacityMAh: 5100, designCapacityMAh: 6000, healthPercent: 85.0, cycleCount: 280),
        ]

        var live = BatteryStats()
        live.fullChargeCapacity = 5100
        live.designCapacity = 6000
        live.health = 85.0
        live.cycleCount = 280
        live.designCycleCount = 1000

        let summary = BatteryLedger.summarize(entries: entries, current: live, manufactureDate: mfg, now: now, calendar: utc)
        #expect(summary.daysRecorded == 4)
        #expect(summary.currentHealthPercent == 85.0)
        #expect(summary.maxCapacityMAh == 5100)
        #expect(summary.designCapacityMAh == 6000)
        #expect(summary.cycleCount == 280)
        #expect(summary.ratedCycleCount == 1000)
        #expect(summary.ageDays == 1686)
        #expect(summary.formattedAge != nil)

        let t30 = try #require(summary.change30d)
        #expect(t30.baselineDayKey == "2026-11-10")
        #expect(t30.spanDays == 30)
        #expect(abs(t30.healthDeltaPercent - (-1.0)) < 0.001)
        #expect(t30.capacityDeltaMAh == -60)
        #expect(t30.cyclesDelta == 25)

        let t90 = try #require(summary.change90d)
        #expect(t90.baselineDayKey == "2026-09-11")
        #expect(t90.spanDays == 90)
        #expect(abs(t90.healthDeltaPercent - (-3.0)) < 0.001)
        #expect(t90.capacityDeltaMAh == -180)
        #expect(t90.cyclesDelta == 70)

        let t365 = try #require(summary.change365d)
        #expect(t365.baselineDayKey == "2025-12-10")
        #expect(t365.spanDays == 365)
        #expect(abs(t365.healthDeltaPercent - (-7.0)) < 0.001)
        #expect(t365.capacityDeltaMAh == -420)
        #expect(t365.cyclesDelta == 160)

        #expect(JSONSerialization.isValidJSONObject(summary.details))
    }

    @Test func omitsTrendsWhenHistoryIsTooShort() {
        let now = date(2026, 12, 10)
        let single = [
            BatteryLedgerEntry(dayKey: "2026-12-10", recordedAt: now, maxCapacityMAh: 5100, designCapacityMAh: 6000, healthPercent: 85.0, cycleCount: 280),
        ]
        let s1 = BatteryLedger.summarize(entries: single, now: now, calendar: utc)
        #expect(s1.change30d == nil && s1.change90d == nil && s1.change365d == nil)

        let fifteenDays = [
            BatteryLedgerEntry(dayKey: "2026-11-25", recordedAt: date(2026, 11, 25), maxCapacityMAh: 5120, designCapacityMAh: 6000, healthPercent: 85.3, cycleCount: 270),
            BatteryLedgerEntry(dayKey: "2026-12-10", recordedAt: now, maxCapacityMAh: 5100, designCapacityMAh: 6000, healthPercent: 85.0, cycleCount: 280),
        ]
        let s2 = BatteryLedger.summarize(entries: fifteenDays, now: now, calendar: utc)
        #expect(s2.change30d == nil && s2.change90d == nil && s2.change365d == nil)
    }
}
