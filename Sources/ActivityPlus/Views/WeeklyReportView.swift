import ActivityCore
import SwiftUI

struct WeeklyReportView: View {
    @Environment(\.density) private var density
    @Environment(AppServices.self) private var services
    @State private var report: WeeklyReport?
    @State private var current = false
    @AppStorage("weeklyReportEnabled") private var notify = true

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: density.stack) {
                CheckUpCard()
                HStack {
                    Picker("", selection: $current) {
                        Text("Last week").tag(false)
                        Text("This week so far").tag(true)
                    }
                    .pickerStyle(.segmented).labelsHidden().frame(width: 260)
                    Spacer()
                    Toggle("Monday notification", isOn: $notify).toggleStyle(.switch).controlSize(.small)
                }
                if let report {
                    Text("\(report.start.formatted(date: .abbreviated, time: .omitted)) – \(report.end.addingTimeInterval(-1).formatted(date: .abbreviated, time: .omitted))")
                        .appFont(.title2, weight: .semibold)
                    if report.topEnergy.isEmpty {
                        ContentUnavailableView("Not enough history yet", systemImage: "calendar",
                                               description: Text("The report fills up while Activity+ runs. Check back after a few days."))
                    } else {
                        totals(report)
                        if !report.biggestIncreases.isEmpty { increases(report) }
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 300), spacing: density.grid)], spacing: density.grid) {
                            ranking(String(localized: "Most energy"), "bolt", .green, report.topEnergy) { String(format: String(localized: "%.1f Wh"), locale: Format.locale, $0.energyWh) }
                            ranking(String(localized: "Most memory (average)"), "memorychip", .purple, report.topMemory) { Format.memory(UInt64($0.averageMemory)) }
                            ranking(String(localized: "Most CPU (average)"), "cpu", .blue, report.topCPU) { Format.percent($0.averageCPU, decimals: 1) }
                            ranking(String(localized: "Most network"), "network", .teal, report.topNetwork) { Format.storage(UInt64($0.networkBytes)) }
                        }
                    }
                } else {
                    ProgressView().frame(maxWidth: .infinity, minHeight: 200)
                }
            }
            .padding(density.page)
        }
        .navigationTitle("Weekly Report")
        .task(id: current) { report = await services.weeklyReport(current: current) }
    }

    private func totals(_ r: WeeklyReport) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 170), spacing: density.space(12))], spacing: density.space(12)) {
            comparison("Energy", String(format: String(localized: "%.0f Wh"), locale: Format.locale, r.totals.energyWh), r.totals.energyWh, r.previousTotals.energyWh, r.hasPreviousWeek)
            comparison(String(localized: "Written to disk"), Format.storage(UInt64(r.totals.diskWritten)), r.totals.diskWritten, r.previousTotals.diskWritten, r.hasPreviousWeek)
            comparison(String(localized: "Downloaded"), Format.storage(UInt64(r.totals.received)), r.totals.received, r.previousTotals.received, r.hasPreviousWeek)
            comparison(String(localized: "Average CPU"), Format.percent(r.totals.averageCPU), r.totals.averageCPU, r.previousTotals.averageCPU, r.hasPreviousWeek)
        }
    }

    private func comparison(_ title: String, _ value: String, _ now: Double, _ before: Double, _ hasBefore: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(LocalizedStringKey(title)).appFont(.caption).foregroundStyle(.secondary)
            BigNumber(text: value, size: 22)
            if hasBefore, before > 0 {
                let change = (now - before) / before * 100
                Text((change >= 0 ? "▲ " : "▼ ") + Format.percent(abs(change)) + String(localized: " vs. week before"))
                    .appFont(.caption).foregroundStyle(change > 10 ? .orange : .secondary)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.cardFill, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(.separator.opacity(0.5)))
    }

    private func increases(_ r: WeeklyReport) -> some View {
        Card {
            CardHeader(title: "Needed a lot more energy than the week before", systemImage: "arrow.up.right", tint: .orange)
            ForEach(r.biggestIncreases) { change in
                HStack {
                    icon(change.bundlePath)
                    Text(change.name)
                    Spacer()
                    Text(String(format: String(localized: "%.1f → %.1f Wh (%.1f×)"), locale: Format.locale, change.before, change.now, change.factor)).monospacedDigit().foregroundStyle(.secondary)
                }
            }
        }
    }

    private func ranking(_ title: String, _ symbol: String, _ tint: Color, _ apps: [HistoryStore.AppTotal], value: @escaping (HistoryStore.AppTotal) -> String) -> some View {
        Card {
            CardHeader(title: title, systemImage: symbol, tint: tint)
            ForEach(Array(apps.enumerated()), id: \.element.id) { index, app in
                HStack(spacing: 8) {
                    Text("\(index + 1)").appFont(.caption, monospacedDigit: true).foregroundStyle(.tertiary).textColumn(width: 14)
                    icon(app.bundlePath)
                    Text(app.name).lineLimit(1)
                    Spacer()
                    Text(value(app)).monospacedDigit().foregroundStyle(.secondary)
                }
                .appFont(.callout)
            }
        }
    }

    @ViewBuilder private func icon(_ bundlePath: String?) -> some View {
        if let bundlePath {
            Image(nsImage: NSWorkspace.shared.icon(forFile: bundlePath)).resizable().frame(width: 18, height: 18)
        } else {
            Image(systemName: "terminal").frame(width: 18, height: 18)
        }
    }
}
