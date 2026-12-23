import ActivityCore
import Charts
import SwiftUI

/// Daily and multi-day network data usage grouped by Wi-Fi network (SSID when available) or interface.
struct NetworkUsageCard: View {
    private enum Grouping: String, CaseIterable, Identifiable {
        case network
        case interface

        var id: String { rawValue }
        var title: LocalizedStringKey {
            switch self {
            case .network: "Networks"
            case .interface: "Interfaces"
            }
        }
    }

    @Environment(AppServices.self) private var services
    @Environment(Monitor.self) private var monitor
    @Environment(\.density) private var density
    @Environment(\.uiScale) private var uiScale

    @State private var range: NetworkUsageRange = .days7
    @State private var grouping: Grouping = .network
    @State private var report = NetworkUsageReport(range: .days7)

    private var activeBuckets: [NetworkUsageBucket] {
        grouping == .network ? report.byNetwork : report.byInterface
    }

    /// Passive check only: never requests Location access automatically.
    private var showsLocationNote: Bool {
        let liveWifiHidden = monitor.snapshot.wifi != nil
            && NetworkUsageAttribution.sanitizedSSID(monitor.snapshot.wifi?.ssid) == nil
        return liveWifiHidden || report.hasUnattributedWiFi
    }

    var body: some View {
        Card {
            headerRow
            if report.isEmpty {
                Text("No network traffic recorded for this period yet. Usage is counted while Activity+ runs.")
                    .appFont(.callout)
                    .foregroundStyle(.secondary)
            } else {
                totalsRow
                if range != .today && report.daily.contains(where: { $0.totalBytes > 0 }) {
                    dailyChart
                }
                breakdownSection
            }
            if showsLocationNote {
                locationNote
            }
        }
        .task(id: "\(range.rawValue)-\(monitor.sampleCount / 3)") {
            let store = services.history
            let selected = range
            let loaded = await Task.detached(priority: .utility) {
                store.networkUsage(selected)
            }.value
            report = loaded
        }
    }

    // MARK: Header & totals

    private var headerRow: some View {
        HStack(spacing: density.grid) {
            CardHeader(title: "Data usage", systemImage: "arrow.up.arrow.down", tint: .teal)
            Picker("", selection: $range) {
                ForEach(NetworkUsageRange.allCases) { option in
                    Text(option.title).tag(option)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 210 * uiScale)
        }
    }

    private var totalsRow: some View {
        HStack(alignment: .firstTextBaseline, spacing: density.grid * 2) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Total").appFont(.caption).foregroundStyle(.secondary)
                BigNumber(text: Format.storage(report.totalBytes), size: 28)
            }
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Circle().fill(.teal).frame(width: 7, height: 7)
                    Text("Received").foregroundStyle(.secondary)
                    Text(Format.storage(report.totalBytesIn)).monospacedDigit().fontWeight(.medium)
                }
                .appFont(.callout)
                HStack(spacing: 6) {
                    Circle().fill(.indigo).frame(width: 7, height: 7)
                    Text("Sent").foregroundStyle(.secondary)
                    Text(Format.storage(report.totalBytesOut)).monospacedDigit().fontWeight(.medium)
                }
                .appFont(.callout)
            }
            Spacer()
            if report.vpnTotalBytes > 0 {
                VStack(alignment: .trailing, spacing: 2) {
                    Label("Via VPN", systemImage: "lock.shield")
                        .appFont(.caption)
                        .foregroundStyle(.secondary)
                    Text(Format.storage(report.vpnTotalBytes))
                        .appFont(.callout, weight: .medium, monospacedDigit: true)
                        .foregroundStyle(.secondary)
                }
                .help("VPN tunnel traffic also crosses your physical connection and is not double-counted in the total.")
            }
        }
    }

    // MARK: Daily bar chart (7d / 30d)

    private struct DaySeriesPoint: Identifiable {
        let dayKey: String
        let date: Date
        let direction: String
        let bytes: Double
        var id: String { "\(dayKey)-\(direction)" }
    }

    private var dailySeries: [DaySeriesPoint] {
        let receivedLabel = String(localized: "Received")
        let sentLabel = String(localized: "Sent")
        var points: [DaySeriesPoint] = []
        points.reserveCapacity(report.daily.count * 2)
        for day in report.daily {
            points.append(DaySeriesPoint(dayKey: day.dayKey, date: day.date, direction: receivedLabel, bytes: Double(day.bytesIn)))
            points.append(DaySeriesPoint(dayKey: day.dayKey, date: day.date, direction: sentLabel, bytes: Double(day.bytesOut)))
        }
        return points
    }

    private var dailyChart: some View {
        let receivedLabel = String(localized: "Received")
        let sentLabel = String(localized: "Sent")
        let maxDay = max(Double(report.daily.map(\.totalBytes).max() ?? 1), 1)
        return Chart(dailySeries) { point in
            BarMark(
                x: .value("Day", point.date, unit: .day),
                y: .value("Bytes", point.bytes)
            )
            .foregroundStyle(by: .value("Direction", point.direction))
            .cornerRadius(2)
        }
        .chartForegroundStyleScale([receivedLabel: Color.teal, sentLabel: Color.indigo])
        .chartYScale(domain: 0...(maxDay * 1.12))
        .chartYAxis {
            AxisMarks(position: .trailing, values: .automatic(desiredCount: 3)) { value in
                AxisGridLine()
                AxisValueLabel {
                    if let v = value.as(Double.self) {
                        Text(Format.storage(UInt64(max(0, v)))).appFont(.caption2).monospacedDigit().fixedSize()
                    }
                }
            }
        }
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: range == .days7 ? 7 : 6)) { value in
                AxisGridLine()
                AxisValueLabel {
                    if let date = value.as(Date.self) {
                        if range == .days7 {
                            Text(date.formatted(.dateTime.weekday(.abbreviated))).appFont(.caption2).fixedSize()
                        } else {
                            Text(date.formatted(.dateTime.month(.abbreviated).day())).appFont(.caption2).fixedSize()
                        }
                    }
                }
            }
        }
        .chartLegend(.hidden)
        .frame(height: 125)
    }

    // MARK: Breakdown list

    private var breakdownSection: some View {
        let buckets = activeBuckets
        let maxBytes = max(buckets.map(\.totalBytes).max() ?? 1, 1)
        return VStack(alignment: .leading, spacing: density.space(8)) {
            Divider()
            HStack {
                Text(grouping == .network ? "By network" : "By interface")
                    .appFont(.subheadline, weight: .semibold)
                    .foregroundStyle(.secondary)
                Spacer()
                Picker("", selection: $grouping) {
                    ForEach(Grouping.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 170 * uiScale)
            }
            ForEach(buckets) { bucket in
                bucketRow(bucket, maxBytes: maxBytes)
            }
        }
    }

    private func bucketRow(_ bucket: NetworkUsageBucket, maxBytes: UInt64) -> some View {
        VStack(alignment: .leading, spacing: density.space(4)) {
            HStack(spacing: density.space(8)) {
                Image(systemName: symbol(for: bucket.kind))
                    .foregroundStyle(bucket.kind == .vpn ? .indigo : .teal)
                    .frame(width: 16)
                Text(bucket.displayLabel)
                    .appFont(.callout, weight: .medium)
                    .lineLimit(1)
                    .truncationMode(.middle)
                if bucket.kind == .vpn {
                    Text("Tunnel")
                        .appFont(.caption2)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Text("↓ \(Format.storage(bucket.bytesIn))  ↑ \(Format.storage(bucket.bytesOut))")
                    .appFont(.caption, monospacedDigit: true)
                    .foregroundStyle(.secondary)
                Text(Format.storage(bucket.totalBytes))
                    .appFont(.callout, weight: .semibold, monospacedDigit: true)
                    .textColumn(width: 74, alignment: .trailing)
            }
            SplitUsageBar(bytesIn: bucket.bytesIn, bytesOut: bucket.bytesOut, scaleMax: maxBytes)
        }
        .padding(.vertical, 1)
    }

    // MARK: Location note

    private var locationNote: some View {
        HStack(spacing: 4) {
            Text("Wi-Fi traffic is grouped together until Wi-Fi network names are available in Location Services.")
            if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_LocationServices") {
                Link("Open Settings", destination: url)
            }
        }
        .appFont(.caption)
        .foregroundStyle(.secondary)
    }

    private func symbol(for kind: NetworkUsageKind) -> String {
        switch kind {
        case .wifi: "wifi"
        case .ethernet: "cable.connector"
        case .hotspot: "personalhotspot"
        case .vpn: "lock.shield"
        case .other: "network"
        }
    }
}

/// Proportional horizontal bar split between received (teal) and sent (indigo) bytes.
private struct SplitUsageBar: View {
    let bytesIn: UInt64
    let bytesOut: UInt64
    let scaleMax: UInt64

    var body: some View {
        GeometryReader { proxy in
            let maxVal = Double(max(scaleMax, 1))
            let totalWidth = max(2, proxy.size.width * min(1, Double(bytesIn &+ bytesOut) / maxVal))
            let total = Double(max(bytesIn &+ bytesOut, 1))
            let inWidth = totalWidth * (Double(bytesIn) / total)
            let outWidth = max(0, totalWidth - inWidth)
            ZStack(alignment: .leading) {
                Capsule().fill(.quaternary)
                HStack(spacing: 0) {
                    if inWidth > 0 { Rectangle().fill(.teal).frame(width: inWidth) }
                    if outWidth > 0 { Rectangle().fill(.indigo).frame(width: outWidth) }
                }
                .clipShape(Capsule())
            }
        }
        .frame(height: 5)
    }
}
