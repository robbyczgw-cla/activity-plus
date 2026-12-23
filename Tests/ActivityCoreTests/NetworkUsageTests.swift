import Darwin
import Foundation
import Testing
@testable import ActivityCore

@Suite("Network data usage")
struct NetworkUsageTests {
    private static var utcCalendar: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        return cal
    }

    private func makeDate(_ year: Int, _ month: Int, _ day: Int, hour: Int = 12) -> Date {
        Self.utcCalendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }

    private func tempDBURL(_ prefix: String = "netusage") -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("\(prefix)-\(UUID().uuidString).sqlite")
    }

    // MARK: - Counter delta tracker

    @Test func counterTrackerPrimesAndComputesNormalDeltas() {
        var tracker = NetworkCounterTracker()
        let t0 = makeDate(2026, 6, 10, hour: 10)
        // Boot lifetime counters must not produce a delta on the first sample.
        let first = tracker.update(counters: [
            "en0": NetworkInterfaceCounters(bytesIn: 5_000_000, bytesOut: 1_000_000),
            "en5": NetworkInterfaceCounters(bytesIn: 200_000, bytesOut: 50_000),
        ], at: t0)
        #expect(first.isEmpty)

        // Normal monotonic increment after 5 s.
        let second = tracker.update(counters: [
            "en0": NetworkInterfaceCounters(bytesIn: 5_500_000, bytesOut: 1_120_000),
            "en5": NetworkInterfaceCounters(bytesIn: 200_000, bytesOut: 50_000),
        ], at: t0.addingTimeInterval(5))
        #expect(second.count == 1)
        #expect(second["en0"] == NetworkInterfaceCounters(bytesIn: 500_000, bytesOut: 120_000))
        #expect(second["en5"] == nil)
    }

    @Test func counterTrackerHandlesResetWrapNewInterfaceAndSpike() {
        var tracker = NetworkCounterTracker()
        let t0 = makeDate(2026, 6, 10, hour: 10)
        _ = tracker.update(counters: [
            "en0": NetworkInterfaceCounters(bytesIn: 4_000_000_000, bytesOut: 900_000_000),
        ], at: t0)

        // Counter reset / wraparound on en0 + newly plugged en5 with large lifetime counter.
        let reset = tracker.update(counters: [
            "en0": NetworkInterfaceCounters(bytesIn: 12_000, bytesOut: 900_050_000),
            "en5": NetworkInterfaceCounters(bytesIn: 800_000_000, bytesOut: 100_000_000),
        ], at: t0.addingTimeInterval(2))
        // bytesIn went backwards -> 0 (no underflow spike); bytesOut increased by 50_000; new en5 -> baseline only.
        #expect(reset["en0"] == NetworkInterfaceCounters(bytesIn: 0, bytesOut: 50_000))
        #expect(reset["en5"] == nil)

        // Subsequent sample counts cleanly from the new baselines.
        let next = tracker.update(counters: [
            "en0": NetworkInterfaceCounters(bytesIn: 22_000, bytesOut: 900_060_000),
            "en5": NetworkInterfaceCounters(bytesIn: 800_300_000, bytesOut: 100_100_000),
        ], at: t0.addingTimeInterval(4))
        #expect(next["en0"] == NetworkInterfaceCounters(bytesIn: 10_000, bytesOut: 10_000))
        #expect(next["en5"] == NetworkInterfaceCounters(bytesIn: 300_000, bytesOut: 100_000))

        // Implausible single-tick spike (> 25 GB/s) is discarded safely.
        let spike = tracker.update(counters: [
            "en0": NetworkInterfaceCounters(bytesIn: 22_000 + 500_000_000_000, bytesOut: 900_070_000),
        ], at: t0.addingTimeInterval(6))
        #expect(spike["en0"] == NetworkInterfaceCounters(bytesIn: 0, bytesOut: 10_000))
    }

    @Test func counterTrackerDropsSleepGapAndRebaselines() {
        var tracker = NetworkCounterTracker()
        let t0 = makeDate(2026, 6, 10, hour: 10)
        _ = tracker.update(counters: ["en0": NetworkInterfaceCounters(bytesIn: 1_000, bytesOut: 1_000)], at: t0)

        // 10-minute sleep gap (> maxSampleGap of 120 s) must not record traffic.
        let afterWake = tracker.update(
            counters: ["en0": NetworkInterfaceCounters(bytesIn: 50_000_000, bytesOut: 10_000_000)],
            at: t0.addingTimeInterval(600)
        )
        #expect(afterWake.isEmpty)

        // Next normal tick resumes cleanly from the post-wake baseline.
        let resumed = tracker.update(
            counters: ["en0": NetworkInterfaceCounters(bytesIn: 50_250_000, bytesOut: 10_050_000)],
            at: t0.addingTimeInterval(602)
        )
        #expect(resumed["en0"] == NetworkInterfaceCounters(bytesIn: 250_000, bytesOut: 50_000))
    }

    // MARK: - Attribution & SSID sanitization

    @Test func ssidSanitizationRejectsRedactedAndEmptyValues() {
        #expect(NetworkUsageAttribution.sanitizedSSID("StudioWiFi") == "StudioWiFi")
        #expect(NetworkUsageAttribution.sanitizedSSID("  Cafe 5G \n") == "Cafe 5G")
        #expect(NetworkUsageAttribution.sanitizedSSID(nil) == nil)
        #expect(NetworkUsageAttribution.sanitizedSSID("") == nil)
        #expect(NetworkUsageAttribution.sanitizedSSID("   ") == nil)
        #expect(NetworkUsageAttribution.sanitizedSSID("<redacted>") == nil)
        #expect(NetworkUsageAttribution.sanitizedSSID("<REDACTED>") == nil)
        #expect(NetworkUsageAttribution.sanitizedSSID("redacted") == nil)
        #expect(NetworkUsageAttribution.sanitizedSSID("(null)") == nil)
    }

    @Test func interfaceClassificationAndFiltering() {
        #expect(NetworkUsageAttribution.isTrackedInterface("en0"))
        #expect(NetworkUsageAttribution.isTrackedInterface("en5"))
        #expect(NetworkUsageAttribution.isTrackedInterface("utun4"))
        #expect(NetworkUsageAttribution.isTrackedInterface("pdp_ip0"))
        #expect(!NetworkUsageAttribution.isTrackedInterface("lo0"))
        #expect(!NetworkUsageAttribution.isTrackedInterface("awdl0"))
        #expect(!NetworkUsageAttribution.isTrackedInterface("llw0"))
        #expect(!NetworkUsageAttribution.isTrackedInterface("bridge0"))
        #expect(!NetworkUsageAttribution.isTrackedInterface("en0", flags: UInt32(IFF_LOOPBACK)))

        #expect(NetworkUsageAttribution.classify(interfaceID: "en0", displayName: "Wi-Fi", wifiInterfaceID: "en0") == .wifi)
        #expect(NetworkUsageAttribution.classify(interfaceID: "en0", displayName: "WLAN") == .wifi)
        #expect(NetworkUsageAttribution.classify(interfaceID: "en5", displayName: "Thunderbolt Ethernet") == .ethernet)
        #expect(NetworkUsageAttribution.classify(interfaceID: "en7", displayName: "iPhone USB") == .hotspot)
        #expect(NetworkUsageAttribution.classify(interfaceID: "pdp_ip0", displayName: "Cellular") == .hotspot)
        #expect(NetworkUsageAttribution.classify(interfaceID: "utun3", displayName: "VPN") == .vpn)
    }

    @Test func attributionOnlyAttachesSSIDToWiFiAndFallsBackWhenRedacted() {
        let meta: [String: NetworkInterfaceMetadata] = [
            "en0": NetworkInterfaceMetadata(id: "en0", displayName: "Wi-Fi", kind: .wifi),
            "en5": NetworkInterfaceMetadata(id: "en5", displayName: "USB Ethernet", kind: .ethernet),
            "utun3": NetworkInterfaceMetadata(id: "utun3", displayName: "VPN", kind: .vpn),
        ]
        let deltas: [String: NetworkInterfaceCounters] = [
            "en0": NetworkInterfaceCounters(bytesIn: 1000, bytesOut: 200),
            "en5": NetworkInterfaceCounters(bytesIn: 500, bytesOut: 100),
            "utun3": NetworkInterfaceCounters(bytesIn: 900, bytesOut: 150),
        ]

        // Known SSID attaches only to Wi-Fi.
        let attributed = NetworkUsageAttribution.attribute(
            deltas: deltas, metadata: meta, wifiInterfaceID: "en0", rawSSID: "LibraryWiFi", activeSeconds: 2
        )
        let wifi = attributed.first { $0.interfaceID == "en0" }
        let eth = attributed.first { $0.interfaceID == "en5" }
        let vpn = attributed.first { $0.interfaceID == "utun3" }
        #expect(wifi?.ssid == "LibraryWiFi")
        #expect(eth?.ssid == nil)
        #expect(vpn?.ssid == nil)

        // Redacted SSID falls back cleanly to nil (bucketed under "Wi-Fi", never "<redacted>").
        let redacted = NetworkUsageAttribution.attribute(
            deltas: ["en0": NetworkInterfaceCounters(bytesIn: 1000, bytesOut: 200)],
            metadata: meta, wifiInterfaceID: "en0", rawSSID: "<redacted>", activeSeconds: 2
        )
        #expect(redacted.count == 1)
        #expect(redacted[0].ssid == nil)
        #expect(redacted[0].interfaceName == "Wi-Fi")
    }

    // MARK: - SQLite persistence, ranges & aggregation

    @Test func persistenceAggregationAndRangesAcrossToday7d30d() throws {
        let url = tempDBURL("netusage-ranges")
        defer { try? FileManager.default.removeItem(at: url) }

        let cal = Self.utcCalendar
        let now = makeDate(2026, 6, 30, hour: 15)
        let daysAgo: (Int) -> Date = { offset in
            cal.date(byAdding: .day, value: -offset, to: now)!
        }

        do {
            let store = HistoryStore(url: url)

            // Today: Wi-Fi with known SSID + VPN tunnel (must not double-count total) + Ethernet
            store.recordNetworkUsage([
                NetworkInterfaceDelta(interfaceID: "en0", interfaceName: "Wi-Fi", kind: .wifi, ssid: "StudioWiFi", bytesIn: 1_000_000, bytesOut: 200_000, activeSeconds: 10),
                NetworkInterfaceDelta(interfaceID: "utun4", interfaceName: "VPN", kind: .vpn, ssid: nil, bytesIn: 800_000, bytesOut: 150_000, activeSeconds: 10),
                NetworkInterfaceDelta(interfaceID: "en5", interfaceName: "Ethernet", kind: .ethernet, ssid: nil, bytesIn: 500_000, bytesOut: 100_000, activeSeconds: 5),
            ], at: now, calendar: cal)

            // Same day, another tick on StudioWiFi (verifies upsert accumulation)
            store.recordNetworkUsage([
                NetworkInterfaceDelta(interfaceID: "en0", interfaceName: "Wi-Fi", kind: .wifi, ssid: "StudioWiFi", bytesIn: 400_000, bytesOut: 100_000, activeSeconds: 4),
            ], at: now.addingTimeInterval(30), calendar: cal)

            // 3 days ago: redacted/nil Wi-Fi SSID (verifies fallback bucket + no duplicate NULL rows)
            store.recordNetworkUsage([
                NetworkInterfaceDelta(interfaceID: "en0", interfaceName: "Wi-Fi", kind: .wifi, ssid: "<redacted>", bytesIn: 300_000, bytesOut: 50_000, activeSeconds: 6),
            ], at: daysAgo(3), calendar: cal)
            store.recordNetworkUsage([
                NetworkInterfaceDelta(interfaceID: "en0", interfaceName: "Wi-Fi", kind: .wifi, ssid: nil, bytesIn: 200_000, bytesOut: 50_000, activeSeconds: 4),
            ], at: daysAgo(3).addingTimeInterval(20), calendar: cal)

            // 15 days ago: second SSID + USB Hotspot (in 30d, outside 7d)
            store.recordNetworkUsage([
                NetworkInterfaceDelta(interfaceID: "en0", interfaceName: "Wi-Fi", kind: .wifi, ssid: "TravelWiFi", bytesIn: 2_000_000, bytesOut: 400_000, activeSeconds: 20),
                NetworkInterfaceDelta(interfaceID: "en7", interfaceName: "iPhone USB", kind: .hotspot, ssid: nil, bytesIn: 600_000, bytesOut: 150_000, activeSeconds: 8),
            ], at: daysAgo(15), calendar: cal)

            // 35 days ago: outside 30d window
            store.recordNetworkUsage([
                NetworkInterfaceDelta(interfaceID: "en0", interfaceName: "Wi-Fi", kind: .wifi, ssid: "OldWiFi", bytesIn: 9_000_000, bytesOut: 1_000_000, activeSeconds: 60),
            ], at: daysAgo(35), calendar: cal)

            store.flush()
        }

        // Reopen from disk to prove SQLite persistence.
        let reopened = HistoryStore(url: url)

        // Today: StudioWiFi (1.4M in, 0.3M out) + Ethernet (0.5M in, 0.1M out); VPN not double-counted.
        let today = reopened.networkUsage(.today, referenceDate: now, calendar: cal)
        #expect(today.totalBytesIn == 1_900_000)
        #expect(today.totalBytesOut == 400_000)
        #expect(today.totalBytes == 2_300_000)
        #expect(today.vpnBytesIn == 800_000)
        #expect(today.vpnBytesOut == 150_000)
        #expect(today.daily.count == 1)
        #expect(today.daily[0].totalBytes == 2_300_000)
        #expect(!today.hasUnattributedWiFi)
        #expect(today.byNetwork.map(\.name) == ["StudioWiFi", "Ethernet"])
        #expect(today.byNetwork[0].activeSeconds == 14)
        #expect(today.byInterface.map(\.interfaceID) == ["en0", "utun4", "en5"])

        // Last 7 days: Today + 3 days ago unattributed Wi-Fi (500k in, 100k out).
        let week = reopened.networkUsage(.days7, referenceDate: now, calendar: cal)
        #expect(week.totalBytesIn == 2_400_000)
        #expect(week.totalBytesOut == 500_000)
        #expect(week.daily.count == 7)
        #expect(week.hasUnattributedWiFi)
        // Unattributed Wi-Fi rows merged cleanly into one bucket named "Wi-Fi", never "<redacted>".
        let unattributed = try #require(week.byNetwork.first { !$0.isSSID && $0.kind == .wifi })
        #expect(unattributed.name == "Wi-Fi")
        #expect(unattributed.displayLabel == "Wi-Fi (en0)")
        #expect(unattributed.bytesIn == 500_000)
        #expect(unattributed.bytesOut == 100_000)
        #expect(unattributed.activeSeconds == 10)
        #expect(!week.byNetwork.contains { $0.name.lowercased().contains("redacted") })

        // Last 30 days: includes 15 days ago (TravelWiFi + iPhone USB), excludes 35 days ago (OldWiFi).
        let month = reopened.networkUsage(.days30, referenceDate: now, calendar: cal)
        #expect(month.totalBytesIn == 5_000_000)
        #expect(month.totalBytesOut == 1_050_000)
        #expect(month.daily.count == 30)
        #expect(month.byNetwork.contains { $0.name == "TravelWiFi" && $0.isSSID })
        #expect(month.byNetwork.contains { $0.name == "iPhone USB" && $0.kind == .hotspot })
        #expect(!month.byNetwork.contains { $0.name == "OldWiFi" })
    }

    @Test func recordViaSystemSnapshotAndLiveUnflushedBuffer() {
        let url = tempDBURL("netusage-live")
        defer { try? FileManager.default.removeItem(at: url) }
        let store = HistoryStore(url: url)

        var snapshot = SystemSnapshot()
        snapshot.date = Date()
        snapshot.interval = 2
        snapshot.networkUsageDeltas = [
            NetworkInterfaceDelta(interfaceID: "en0", interfaceName: "Wi-Fi", kind: .wifi, ssid: "HomeNet", bytesIn: 250_000, bytesOut: 50_000, activeSeconds: 2)
        ]
        store.record(snapshot)

        // Immediately visible via live buffer before flush().
        let live = store.networkUsage(.today)
        #expect(live.totalBytesIn == 250_000)
        #expect(live.totalBytesOut == 50_000)
        #expect(live.byNetwork.first?.name == "HomeNet")

        // Still exact (not double-counted) after flush().
        store.flush()
        let flushed = store.networkUsage(.today)
        #expect(flushed.totalBytesIn == 250_000)
        #expect(flushed.totalBytesOut == 50_000)
    }

    @Test func pruningRetains90DaysAndDeletesOlderRows() {
        let url = tempDBURL("netusage-prune")
        defer { try? FileManager.default.removeItem(at: url) }
        let cal = Self.utcCalendar
        let now = makeDate(2026, 6, 30, hour: 12)
        let daysAgo: (Int) -> Date = { cal.date(byAdding: .day, value: -$0, to: now)! }

        let store = HistoryStore(url: url)
        // Day 0 (today), Day 89 (kept in 90-day window), Day 90 (pruned), Day 120 (pruned).
        for offset in [0, 89, 90, 120] {
            store.recordNetworkUsage([
                NetworkInterfaceDelta(interfaceID: "en0", interfaceName: "Wi-Fi", kind: .wifi, ssid: "Net\(offset)", bytesIn: 100_000, bytesOut: 10_000, activeSeconds: 5)
            ], at: daysAgo(offset), calendar: cal)
        }
        store.flush()
        store.pruneNetworkUsage(keepDays: 90, referenceDate: now, calendar: cal)

        // Verify exact surviving rows in SQLite.
        let survivingDays: [String] = store.queue.sync {
            store.query("SELECT day_key FROM network_usage_daily ORDER BY day_key ASC") { HistoryStore.text($0, 0) }
        }
        #expect(survivingDays == [
            NetworkUsageDayKey.string(for: daysAgo(89), calendar: cal),
            NetworkUsageDayKey.string(for: now, calendar: cal),
        ])

        store.eraseAll()
        let afterErase = store.networkUsage(.days30, referenceDate: now, calendar: cal)
        #expect(afterErase.isEmpty)
    }
}
