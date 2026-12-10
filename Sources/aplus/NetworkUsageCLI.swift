import ActivityCore
import Foundation

/// CLI (`aplus --net-usage [today|7d|30d] [--json]`) and MCP (`network_usage`) formatting helpers.
enum NetworkUsageCLI {
    static func run(arguments: [String]) {
        let argSet = Set(arguments.dropFirst())
        let rangeArg = arguments.firstIndex(of: "--net-usage").flatMap { idx -> String? in
            let next = arguments.index(after: idx)
            guard next < arguments.count, !arguments[next].hasPrefix("-") else { return nil }
            return arguments[next]
        }
        let range = rangeArg.flatMap(NetworkUsageRange.init(cliValue:)) ?? .days7
        let report = HistoryStore().networkUsage(range)

        if argSet.contains("--json") {
            let payload = jsonObject(for: report)
            if let data = try? JSONSerialization.data(withJSONObject: payload, options: [.prettyPrinted, .sortedKeys]) {
                print(String(decoding: data, as: UTF8.self))
            }
            return
        }

        print("Network usage (\(range.rawValue)): \(Format.storage(report.totalBytes)) total  ·  ↓ \(Format.storage(report.totalBytesIn))  ↑ \(Format.storage(report.totalBytesOut))")
        if report.vpnTotalBytes > 0 {
            print("Via VPN tunnel: \(Format.storage(report.vpnTotalBytes))  (↓ \(Format.storage(report.vpnBytesIn))  ↑ \(Format.storage(report.vpnBytesOut)), not double-counted in total)")
        }
        if report.isEmpty {
            print("No network usage recorded for this range yet.")
            return
        }
        if !report.byNetwork.isEmpty {
            print("\nBy network:")
            for bucket in report.byNetwork {
                print("  \(pad(bucket.displayLabel, 26)) \(lpad(Format.storage(bucket.totalBytes), 10))  (↓ \(Format.storage(bucket.bytesIn))  ↑ \(Format.storage(bucket.bytesOut)))")
            }
        }
        if !report.byInterface.isEmpty {
            print("\nBy interface:")
            for bucket in report.byInterface {
                print("  \(pad(bucket.displayLabel, 26)) \(lpad(Format.storage(bucket.totalBytes), 10))  (↓ \(Format.storage(bucket.bytesIn))  ↑ \(Format.storage(bucket.bytesOut)))")
            }
        }
        let activeDays = report.daily.filter { $0.totalBytes > 0 }
        if range != .today && !activeDays.isEmpty {
            print("\nDaily totals:")
            for day in activeDays {
                print("  \(day.dayKey)  \(lpad(Format.storage(day.totalBytes), 10))  (↓ \(Format.storage(day.bytesIn))  ↑ \(Format.storage(day.bytesOut)))")
            }
        }
        if report.hasUnattributedWiFi {
            print("\nNote: Wi-Fi network names are hidden by macOS without Location access; Wi-Fi traffic is grouped under the interface name.")
        }
    }

    static func mcpResult(_ args: [String: Any]) -> [String: Any] {
        let range = (args["range"] as? String).flatMap(NetworkUsageRange.init(cliValue:)) ?? .days7
        let report = HistoryStore().networkUsage(range)
        return jsonObject(for: report)
    }

    static func jsonObject(for report: NetworkUsageReport) -> [String: Any] {
        func bucketObject(_ b: NetworkUsageBucket) -> [String: Any] {
            [
                "id": b.id,
                "name": b.name,
                "display_label": b.displayLabel,
                "interface_id": b.interfaceID as Any? ?? NSNull(),
                "kind": b.kind.rawValue,
                "is_ssid": b.isSSID,
                "bytes_in": b.bytesIn,
                "bytes_out": b.bytesOut,
                "total_bytes": b.totalBytes,
                "formatted_in": Format.storage(b.bytesIn),
                "formatted_out": Format.storage(b.bytesOut),
                "formatted_total": Format.storage(b.totalBytes),
                "active_seconds": b.activeSeconds.rounded(),
            ]
        }

        var notes: [String] = []
        if report.isEmpty {
            notes.append("No network data usage has been recorded in this range yet.")
        }
        if report.hasUnattributedWiFi {
            notes.append("macOS hides Wi-Fi SSIDs without Location access; Wi-Fi traffic is grouped under the interface name.")
        }
        if report.vpnTotalBytes > 0 {
            notes.append("VPN tunnel traffic is reported separately and not double-counted in the physical total.")
        }

        var result: [String: Any] = [
            "available": true,
            "range": report.range.rawValue,
            "total_bytes": report.totalBytes,
            "formatted_total": Format.storage(report.totalBytes),
            "bytes_in": report.totalBytesIn,
            "formatted_in": Format.storage(report.totalBytesIn),
            "bytes_out": report.totalBytesOut,
            "formatted_out": Format.storage(report.totalBytesOut),
            "vpn_bytes": report.vpnTotalBytes,
            "formatted_vpn": Format.storage(report.vpnTotalBytes),
            "has_unattributed_wifi": report.hasUnattributedWiFi,
            "by_network": report.byNetwork.map(bucketObject),
            "by_interface": report.byInterface.map(bucketObject),
            "daily": report.daily.map { day -> [String: Any] in
                [
                    "day": day.dayKey,
                    "bytes_in": day.bytesIn,
                    "bytes_out": day.bytesOut,
                    "total_bytes": day.totalBytes,
                    "formatted_total": Format.storage(day.totalBytes),
                ]
            },
        ]
        if !notes.isEmpty { result["note"] = notes.joined(separator: " ") }
        return result
    }

    private static func pad(_ s: String, _ n: Int) -> String {
        s.count >= n ? String(s.prefix(n)) : s + String(repeating: " ", count: n - s.count)
    }

    private static func lpad(_ s: String, _ n: Int) -> String {
        s.count >= n ? s : String(repeating: " ", count: n - s.count) + s
    }
}
