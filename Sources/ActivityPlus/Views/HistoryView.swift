import ActivityCore
import Charts
import SwiftUI

struct HistoryView: View {
    @Environment(\.density) private var density
    @Environment(AppServices.self) private var services
    @State private var range: HistoryStore.Range = .hours24
    @State private var metric: Metric = .cpu
    @State private var points: [HistoryStore.SystemPoint] = []
    @State private var apps: [HistoryStore.AppTotal] = []
    @State private var today = HistoryStore.Totals()
    @State private var week = HistoryStore.Totals()
    @State private var selectedDate: Date?
    @State private var around: [ProcessTotal] = []
    @State private var expanded: Set<String> = []
    @State private var appProcesses: [String: [ProcessTotal]] = [:]
    @State private var markers = HistoryMarkers()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: density.stack) {
                HStack {
                    Picker("Range", selection: $range) {
                        ForEach(HistoryStore.Range.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 260)
                    Spacer()
                    Picker("Metric", selection: $metric) {
                        ForEach(Metric.allCases) { Label($0.title, systemImage: $0.systemImage).tag($0) }
                    }
                    .frame(width: 180)
                }

                LazyVGrid(columns: [GridItem(.adaptive(minimum: 170), spacing: density.space(12))], spacing: density.space(12)) {
                    total("Written today", Format.storage(UInt64(today.diskWritten)), .orange)
                    total(String(localized: "Downloaded today"), Format.storage(UInt64(today.received)), .teal)
                    total(String(localized: "Downloaded, 7 days"), Format.storage(UInt64(week.received)), .teal)
                    total(String(localized: "Uploaded, 7 days"), Format.storage(UInt64(week.sent)), .indigo)
                    if today.energyWh > 0 { total(String(localized: "Energy today"), String(format: String(localized: "%.0f Wh"), locale: Format.locale, today.energyWh), .green) }
                }

                Card {
                    CardHeader(title: metric.title, systemImage: metric.systemImage, tint: metric.tint, trailing: String(localized: "last \(range.rawValue)"))
                    if points.count < 2 {
                        Text("History fills up while Activity+ runs. Come back in a few minutes.")
                            .foregroundStyle(.secondary).frame(maxWidth: .infinity, minHeight: 180)
                    } else {
                        chart.frame(height: 220)
                        spikeDetail
                        HistoryMarkerList(markers: markers) { selectedDate = $0 }
                    }
                }

                ConditionsCard(points: points, range: range, selectedDate: selectedDate)

                Card {
                    CardHeader(title: "Apps that used the most", systemImage: "list.number", tint: metric.tint, trailing: String(localized: "last \(range.rawValue)"))
                    let sorted = apps.sorted { value($0) > value($1) }.prefix(15)
                    let top = sorted.first.map(value) ?? 1
                    if sorted.isEmpty {
                        Text("No app data yet for this period.").foregroundStyle(.secondary)
                    }
                    ForEach(Array(sorted)) { app in
                        HStack(spacing: 10) {
                            Image(systemName: expanded.contains(app.appID) ? "chevron.down" : "chevron.right")
                                .appFont(.caption2).foregroundStyle(.secondary).frame(width: 10)
                            if let path = app.bundlePath {
                                Image(nsImage: NSWorkspace.shared.icon(forFile: path)).resizable().frame(width: 20, height: 20)
                            } else {
                                Image(systemName: "terminal").frame(width: 20, height: 20)
                            }
                            Text(app.name).lineLimit(1)
                            Spacer()
                            UsageBar(fraction: value(app) / max(top, 0.000_1), tint: metric.tint).frame(width: 120)
                            Text(format(app)).monospacedDigit().textColumn(width: 90, alignment: .trailing)
                        }
                        .appFont(.callout)
                        .contentShape(Rectangle())
                        .onTapGesture { toggle(app.appID) }
                        if expanded.contains(app.appID) {
                            let processes = appProcesses[app.appID] ?? []
                            if processes.isEmpty {
                                Text("No process details for this period (they are kept from version 0.2.5 on, for apps with several processes).")
                                    .appFont(.caption).foregroundStyle(.secondary).padding(.leading, 40)
                            }
                            ForEach(processes) { p in processRow(p, indent: 40) }
                        }
                    }
                }
                Text("Stored on this Mac in \(services.history.url.path.replacingOccurrences(of: NSHomeDirectory(), with: "~")) (\(Format.storage(services.history.fileSize))).")
                    .appFont(.caption).foregroundStyle(.tertiary)
            }
            .padding(density.page)
        }
        .navigationTitle("History")
        .onChange(of: selectedDate) { _, date in loadAround(date) }
        .task(id: "\(range.rawValue)") {
            expanded = []; appProcesses = [:]; selectedDate = nil
            await load()
            // Opened from "Slow moments": switch to a range that contains the moment, then select it.
            if let focus = HistoryFocus.pending {
                if HistoryFocus.range(for: focus) != range { range = HistoryFocus.range(for: focus); return }
                HistoryFocus.pending = nil
                selectedDate = focus
            }
            // Snapshots: ACTIVITYPLUS_HISTORY_SELECT=<minutes ago> preselects a moment and expands the top app.
            if let minutes = Double(ProcessInfo.processInfo.environment["ACTIVITYPLUS_HISTORY_SELECT"] ?? "") {
                selectedDate = Date().addingTimeInterval(-minutes * 60)
                if let top = apps.max(by: { value($0) < value($1) }) { toggle(top.appID) }
            }
        }
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(60))
                await load()
            }
        }
    }

    @ChartContentBuilder private func marks(_ p: HistoryStore.SystemPoint) -> some ChartContent {
        switch metric {
        case .cpu: LineMark(x: .value("Time", p.date), y: .value("CPU", p.cpu)).foregroundStyle(metric.tint)
        case .memory: LineMark(x: .value("Time", p.date), y: .value("Memory", p.memory)).foregroundStyle(metric.tint)
        case .gpu: LineMark(x: .value("Time", p.date), y: .value("GPU", p.gpu)).foregroundStyle(metric.tint)
        case .disk: LineMark(x: .value("Time", p.date), y: .value("Disk", p.diskRead + p.diskWrite)).foregroundStyle(metric.tint)
        case .network: LineMark(x: .value("Time", p.date), y: .value("Network", p.netIn + p.netOut)).foregroundStyle(metric.tint)
        case .energy: LineMark(x: .value("Time", p.date), y: .value("Power", p.power ?? 0)).foregroundStyle(metric.tint)
        }
    }

    private var chart: some View {
        Chart {
            ForEach(points) { point in marks(point) }
            markers.content
            if let selectedDate {
                RuleMark(x: .value("Selected", selectedDate)).foregroundStyle(.secondary.opacity(0.5))
            }
        }
            .chartXSelection(value: $selectedDate)
            .chartXScale(domain: ConditionsCard.domain(range))
            .chartYAxis {
                AxisMarks(position: .trailing) { value in
                    AxisGridLine()
                    AxisValueLabel { if let v = value.as(Double.self) { Text(metric.format(v)).frame(width: ConditionsCard.axisWidth, alignment: .leading) } }
                }
            }
    }

    /// Who was busy at the moment you point at: apps and the child processes behind them.
    @ViewBuilder private var spikeDetail: some View {
        if let selectedDate {
            VStack(alignment: .leading, spacing: 4) {
                Text("Around \(selectedDate.formatted(date: range == .hours12 || range == .hours24 ? .omitted : .abbreviated, time: .shortened)) (5-minute window)")
                    .appFont(.caption, weight: .semibold).foregroundStyle(.secondary)
                if around.isEmpty {
                    Text("No process details for this moment. They are kept for apps with several processes, from version 0.2.5 on.")
                        .appFont(.caption).foregroundStyle(.secondary)
                }
                ForEach(around) { p in processRow(p, indent: 0, showApp: true) }
            }
            .padding(.top, 6)
        } else {
            Text("Point at the chart to see which processes were behind a spike.").appFont(.caption).foregroundStyle(.tertiary)
        }
    }

    private func processRow(_ p: ProcessTotal, indent: CGFloat, showApp: Bool = false) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "terminal").appFont(.caption).foregroundStyle(.secondary)
            if showApp { Text(p.appName).fontWeight(.medium).lineLimit(1) }
            Text(p.command.isEmpty ? p.name : p.command).appFont(.callout, monospaced: true).lineLimit(1).truncationMode(.middle)
                .foregroundStyle(showApp ? .secondary : .primary)
            Text(verbatim: "pid \(p.pid)").appFont(.caption2).foregroundStyle(.tertiary)
            Spacer()
            Text(metric == .memory ? Format.memory(UInt64(p.peakMemory)) + String(localized: " peak")
                 : metric == .disk ? Format.storage(UInt64(p.diskBytes))
                 : metric == .network ? Format.storage(UInt64(p.networkBytes))
                 : Format.percent(p.averageCPU, decimals: 1))
                .monospacedDigit().foregroundStyle(.secondary)
        }
        .appFont(.callout)
        .padding(.leading, indent)
    }

    private func toggle(_ appID: String) {
        if expanded.contains(appID) { expanded.remove(appID); return }
        expanded.insert(appID)
        let store = services.history, end = Date(), start = end.addingTimeInterval(-range.seconds)
        Task.detached(priority: .userInitiated) {
            let processes = store.topProcesses(appID: appID, from: start, to: end)
            await MainActor.run { appProcesses[appID] = processes }
        }
    }

    private func loadAround(_ date: Date?) {
        guard let date else { around = []; return }
        let store = services.history
        Task.detached(priority: .userInitiated) {
            let result = store.processesAround(date)
            await MainActor.run { if selectedDate == date { around = result } }
        }
    }

    private func total(_ title: String, _ value: String, _ tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Circle().fill(tint).frame(width: 7, height: 7)
                Text(LocalizedStringKey(title)).appFont(.caption).foregroundStyle(.secondary)
            }
            BigNumber(text: value, size: 22)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.cardFill, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(.separator.opacity(0.5)))
    }

    private func value(_ app: HistoryStore.AppTotal) -> Double {
        switch metric {
        case .cpu: app.averageCPU
        case .memory: app.averageMemory
        case .gpu: app.gpuAverage
        case .disk: app.diskBytes
        case .network: app.networkBytes
        case .energy: app.energyWh
        }
    }

    private func format(_ app: HistoryStore.AppTotal) -> String {
        switch metric {
        case .cpu, .gpu: Format.percent(value(app), decimals: 1) + String(localized: " avg")
        case .memory: Format.memory(UInt64(app.averageMemory)) + String(localized: " avg")
        case .disk, .network: Format.storage(UInt64(value(app)))
        case .energy: String(format: String(localized: "%.1f Wh"), locale: Format.locale, app.energyWh)
        }
    }

    private func load() async {
        let store = services.history
        let range = range
        let startOfDay = Calendar.current.startOfDay(for: Date())
        let result = await Task.detached(priority: .utility) {
            (store.systemSeries(range), store.topApps(range), store.totals(since: startOfDay),
             store.totals(since: Date().addingTimeInterval(-7 * 86_400)))
        }.value
        points = result.0
        apps = result.1
        today = result.2
        week = result.3
        markers = await HistoryMarkers.load(store, range: range)
    }
}
