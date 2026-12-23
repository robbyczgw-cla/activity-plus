import ActivityCore
import Charts
import SwiftUI

/// Long-term battery health ledger (coconutBattery-style): manufacture date, age, capacity vs design,
/// 30/90/365-day trends, and a historical health / capacity chart.
struct BatteryLedgerCard: View {
    private enum ChartMetric: String, CaseIterable, Identifiable {
        case health, capacity
        var id: String { rawValue }
    }

    @Environment(\.density) private var density
    @Environment(AppServices.self) private var services
    let battery: BatteryStats

    @State private var entries: [BatteryLedgerEntry] = []
    @State private var manufactureDate: Date?
    @State private var loaded = false
    @State private var metric: ChartMetric = .health

    private var summary: BatteryLedgerSummary {
        BatteryLedger.summarize(entries: entries, current: battery, manufactureDate: manufactureDate)
    }

    var body: some View {
        let s = summary
        Card {
            CardHeader(title: "Battery health ledger", systemImage: "chart.line.uptrend.xyaxis",
                       tint: .pink, trailing: trailingLabel(s))

            HStack(alignment: .top, spacing: density.space(22)) {
                metricFigure("Health", s.currentHealthPercent.map { Format.percent($0, decimals: 1) } ?? "–")
                if let full = s.maxCapacityMAh, let design = s.designCapacityMAh {
                    metricFigure("Full vs design", "\(full.formatted()) / \(design.formatted()) mAh")
                }
                if let cycles = s.cycleCount {
                    let rated = s.ratedCycleCount.map { " / \($0.formatted())" } ?? ""
                    metricFigure("Cycles", "\(cycles.formatted())\(rated)")
                }
                if let age = s.formattedAge {
                    metricFigure("Battery age", age)
                }
                Spacer(minLength: 0)
            }

            if s.entries.count >= 2 {
                HStack {
                    Text(metric == .health ? "Health over time" : "Full-charge capacity over time")
                        .appFont(.caption, weight: .semibold)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Picker("", selection: $metric) {
                        Text("Health %").tag(ChartMetric.health)
                        Text("Capacity (mAh)").tag(ChartMetric.capacity)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(width: 210)
                }
                ledgerChart(s.entries)
                    .frame(height: 155)
            } else if loaded {
                Text("Activity+ saves one battery health snapshot per day and keeps years of history. Check back once at least two days are recorded to see the trend chart.")
                    .appFont(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            let trends = [s.change30d, s.change90d, s.change365d].compactMap { $0 }
            if !trends.isEmpty {
                Divider()
                ForEach(trends, id: \.windowDays) { trend in
                    StatLine(label: trendLabel(trend.windowDays), value: trendValue(trend))
                }
            }

            Divider()

            if let mfg = s.manufactureDate {
                StatLine(label: "Manufactured", value: mfg.formatted(date: .abbreviated, time: .omitted))
            }
            if let first = s.entries.first {
                StatLine(label: "Ledger started", value: first.dayDate.formatted(date: .abbreviated, time: .omitted))
            }
            if let design = s.designCapacityMAh, let full = s.maxCapacityMAh {
                let lost = max(0, design - full)
                StatLine(label: "Capacity lost since new", value: "\(lost.formatted()) mAh")
            }
        }
        .task {
            let mfg = await Task.detached(priority: .utility) {
                BatteryLedger.readManufactureDate()
            }.value
            manufactureDate = mfg
        }
        .task(id: services.batteryLedgerRevision) {
            await loadEntries()
        }
    }

    private func trailingLabel(_ s: BatteryLedgerSummary) -> String? {
        guard loaded else { return String(localized: "loading…") }
        guard s.daysRecorded > 0 else { return nil }
        if s.daysRecorded == 1 { return String(localized: "1 day recorded") }
        return String(localized: "\(s.daysRecorded) days recorded")
    }

    private func metricFigure(_ title: LocalizedStringKey, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .appFont(.caption)
                .foregroundStyle(.secondary)
            Text(value)
                .appFont(.title3, weight: .semibold, monospacedDigit: true)
                .lineLimit(1)
        }
    }

    private func ledgerChart(_ items: [BatteryLedgerEntry]) -> some View {
        let values = items.map { metric == .health ? $0.healthPercent : Double($0.maxCapacityMAh) }
        let domain = chartDomain(values: values, isPercent: metric == .health)
        let tint: Color = metric == .health ? .pink : .green

        return Chart(items) { entry in
            let y = metric == .health ? entry.healthPercent : Double(entry.maxCapacityMAh)
            AreaMark(
                x: .value("Date", entry.dayDate),
                yStart: .value("Floor", domain.lowerBound),
                yEnd: .value(metric == .health ? "Health" : "Capacity", y)
            )
            .foregroundStyle(tint.opacity(0.16).gradient)
            .interpolationMethod(.monotone)

            LineMark(
                x: .value("Date", entry.dayDate),
                y: .value(metric == .health ? "Health" : "Capacity", y)
            )
            .foregroundStyle(tint)
            .lineStyle(StrokeStyle(lineWidth: 2))
            .interpolationMethod(.monotone)

            if items.count <= 31 {
                PointMark(
                    x: .value("Date", entry.dayDate),
                    y: .value(metric == .health ? "Health" : "Capacity", y)
                )
                .foregroundStyle(tint)
                .symbolSize(20)
            }
        }
        .chartYScale(domain: domain)
        .chartYAxis {
            AxisMarks(position: .trailing, values: .automatic(desiredCount: 4)) { value in
                AxisGridLine()
                AxisValueLabel {
                    if let v = value.as(Double.self) {
                        Text(metric == .health ? Format.percent(v, decimals: 0) : "\(Int(v.rounded()).formatted()) mAh")
                            .appFont(.caption2, monospacedDigit: true)
                    }
                }
            }
        }
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 5)) { value in
                AxisGridLine()
                AxisValueLabel {
                    if let d = value.as(Date.self) {
                        Text(d.formatted(.dateTime.month(.abbreviated).day()))
                            .appFont(.caption2)
                    }
                }
            }
        }
    }

    private func chartDomain(values: [Double], isPercent: Bool) -> ClosedRange<Double> {
        let low = values.min() ?? 0
        let high = values.max() ?? (isPercent ? 100 : 5000)
        if isPercent {
            let span = max(4, high - low)
            let pad = max(1.5, span * 0.25)
            let lower = max(0, (low - pad).rounded(.down))
            let upper = min(100, (high + pad).rounded(.up))
            return lower < upper ? lower...upper : max(0, upper - 5)...upper
        } else {
            let span = max(200, high - low)
            let pad = max(80, span * 0.25)
            let lower = max(0, ((low - pad) / 50).rounded(.down) * 50)
            let upper = ((high + pad) / 50).rounded(.up) * 50
            return lower < upper ? lower...upper : max(0, upper - 200)...upper
        }
    }

    private func trendLabel(_ windowDays: Int) -> String {
        switch windowDays {
        case 30: "Last 30 days"
        case 90: "Last 90 days"
        default: "Last 365 days"
        }
    }

    private func trendValue(_ trend: BatteryTrend) -> String {
        let healthText = String(format: "%+.1f %%", locale: Format.locale, trend.healthDeltaPercent)
        let capText = String(format: "%+d mAh", locale: Format.locale, trend.capacityDeltaMAh)
        let cyclesText = String(format: "%+d", locale: Format.locale, trend.cyclesDelta)
        return String(localized: "\(healthText) · \(capText) · \(cyclesText) cycles")
    }

    private func loadEntries() async {
        let store = services.history
        let snapshot = battery
        let rows = await Task.detached(priority: .utility) { () -> [BatteryLedgerEntry] in
            var current = store.batteryLedgerEntries()
            let today = BatteryLedger.dayKey(for: Date())
            if current.last?.dayKey != today {
                store.recordBatteryLedger(snapshot)
                current = store.batteryLedgerEntries()
            }
            return current
        }.value
        entries = rows
        loaded = true
    }
}
