import ActivityCore
import SwiftUI

/// The cards on the Overview page; order and visibility are chosen in Settings → Window.
enum OverviewCard: String, CaseIterable, Identifiable {
    case cpu, memory, gpu, disk, network, battery, temperature, insights, busiest
    var id: String { rawValue }
    var title: String {
        switch self {
        case .cpu: String(localized: "CPU")
        case .memory: String(localized: "Memory")
        case .gpu: String(localized: "GPU")
        case .disk: String(localized: "Disk")
        case .network: String(localized: "Network")
        case .battery: String(localized: "Battery")
        case .temperature: String(localized: "Temperatures")
        case .insights: String(localized: "Unusual activity")
        case .busiest: String(localized: "Busiest right now")
        }
    }

    static let defaultOrder = allCases.map(\.rawValue).joined(separator: ",")

    /// The stored order, with cards added in newer versions appended at the end.
    static func ordered(_ stored: String) -> [OverviewCard] {
        var cards = stored.split(separator: ",").compactMap { OverviewCard(rawValue: String($0)) }
        for card in allCases where !cards.contains(card) { cards.append(card) }
        return cards
    }
}

struct OverviewView: View {
    @Environment(\.density) private var density
    @Environment(Monitor.self) private var monitor
    @Environment(AppServices.self) private var services
    @Binding var selection: SidebarItem?
    @AppStorage("overviewCards") private var cardOrder = OverviewCard.defaultOrder
    @AppStorage("hiddenOverviewCards") private var hiddenCards = ""

    private var visible: [OverviewCard] {
        let hidden = Set(hiddenCards.split(separator: ",").map(String.init))
        return OverviewCard.ordered(cardOrder).filter { !hidden.contains($0.rawValue) }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: density.space(18)) {
                VerdictLine { selection = .diagnosis }
                PrivacyBanner()
                let lanes = visible.compactMap(lane)
                if !lanes.isEmpty {
                    VitalsRecorder(lanes: lanes, times: monitor.history.times.values) { selection = $0 }
                }
                if visible.contains(.insights), !services.anomalies.isEmpty {
                    InsightsCard(anomalies: services.anomalies)
                }
                if visible.contains(.busiest) {
                    Card {
                        CardHeader(title: "Busiest right now", systemImage: "flame", tint: .orange,
                                   trailing: String(localized: "\(monitor.snapshot.processCount) processes in \(monitor.snapshot.apps.count) apps"))
                        AppListView(metric: .cpu, limit: 6)
                    }
                }
                OverviewStatusCards()
            }
            .padding(density.page)
        }
    }

    private func lane(_ card: OverviewCard) -> VitalsLane? {
        let s = monitor.snapshot
        let h = monitor.history
        func percent(_ v: Double) -> String { Format.percent(v) }
        switch card {
        case .cpu:
            return VitalsLane(id: card.id, page: .metric(.cpu), title: card.title, symbol: Metric.cpu.systemImage, tint: Metric.cpu.tint,
                              values: h.cpu.values, top: 100, current: percent(s.cpu.total), format: percent,
                              details: [(String(localized: "Average"), percent(h.cpu.average)), (String(localized: "Peak"), percent(h.cpu.peak))])
        case .memory:
            return VitalsLane(id: card.id, page: .metric(.memory), title: card.title, symbol: Metric.memory.systemImage, tint: Metric.memory.tint,
                              values: h.memory.values, top: Double(s.memory.total), current: Format.memory(s.memory.used), format: { Format.memory(UInt64($0)) },
                              details: [(String(localized: "Installed"), Format.memory(s.memory.total)), (String(localized: "Pressure"), s.memory.pressure.label)])
        case .gpu:
            guard let gpu = s.gpu else { return nil }
            return VitalsLane(id: card.id, page: .metric(.gpu), title: card.title, symbol: Metric.gpu.systemImage, tint: Metric.gpu.tint,
                              values: h.gpu.values, top: 100, current: percent(gpu.utilization), format: percent,
                              details: [(String(localized: "Average"), percent(h.gpu.average)), (String(localized: "Memory"), Format.memory(gpu.memoryInUse))])
        case .disk:
            return VitalsLane(id: card.id, page: .metric(.disk), title: card.title, symbol: Metric.disk.systemImage, tint: Metric.disk.tint,
                              values: zip(h.diskRead.values, h.diskWrite.values).map(+), current: Format.rate(s.disk.readRate + s.disk.writeRate), format: Format.rate,
                              details: [(String(localized: "Free"), Format.storage(s.disk.free)),
                                        (String(localized: "Written today"), Format.storage(UInt64(max(services.today.diskWritten, Double(s.disk.writtenSinceLaunch)))))])
        case .network:
            let since = Double(s.network.receivedSinceLaunch + s.network.sentSinceLaunch)
            return VitalsLane(id: card.id, page: .metric(.network), title: card.title, symbol: Metric.network.systemImage, tint: Metric.network.tint,
                              values: h.netIn.values, current: Format.networkRate(s.network.inRate), format: Format.networkRate,
                              details: [(String(localized: "Uploading"), Format.networkRate(s.network.outRate)),
                                        (String(localized: "Today"), Format.storage(UInt64(max(services.today.received + services.today.sent, since))))])
        case .battery:
            guard let battery = s.battery else { return nil }
            return VitalsLane(id: card.id, page: .battery, title: card.title, symbol: BatteryView.symbol(for: battery), tint: .green,
                              values: h.battery.values, top: 100, current: percent(battery.percent), format: percent,
                              details: [battery.timeRemaining.map { (String(localized: "Remaining"), Format.duration($0)) }
                                            ?? (String(localized: "Health"), battery.health.map { percent($0) } ?? "–"),
                                        (String(localized: "Power draw"), battery.systemPower.map(Format.watts) ?? "–")])
        case .temperature:
            guard let temperature = s.sensors.cpuTemperature else { return nil }
            var details = [(label: String(localized: "GPU"), value: s.sensors.gpuTemperature.map { Format.temperature($0) } ?? "–")]
            if let fan = s.sensors.fans.map(\.rpm).max() { details.append((String(localized: "Fans"), String(localized: "\(Int(fan)) rpm"))) }
            return VitalsLane(id: card.id, page: .sensors, title: card.title, symbol: "thermometer.medium", tint: SensorsView.color(for: temperature),
                              values: h.cpuTemperature.values, top: 110, current: Format.temperature(temperature), format: { Format.temperature($0) },
                              details: details)
        case .insights, .busiest:
            return nil
        }
    }
}

/// Apps doing something unusual compared with their own history.
struct InsightsCard: View {
    let anomalies: [Anomaly]

    var body: some View {
        Card {
            CardHeader(title: "Unusual activity", systemImage: "sparkle.magnifyingglass", tint: .purple, trailing: "compared with the last 7 days")
            ForEach(anomalies) { anomaly in
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: anomaly.kind == .leak ? "drop.triangle" : (anomaly.kind == .cpu ? "cpu" : "memorychip"))
                        .foregroundStyle(.purple).frame(width: 18)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(anomaly.title).fontWeight(.medium)
                        Text(anomaly.detail).appFont(.callout).foregroundStyle(.secondary)
                    }
                }
            }
        }
    }
}

struct PressureBadge: View {
    let pressure: MemoryPressure

    var body: some View {
        Text(pressure.label)
            .appFont(.caption, weight: .semibold)
            .padding(.horizontal, 8).padding(.vertical, 3)
            .background(color.opacity(0.15), in: Capsule())
            .foregroundStyle(color)
    }

    private var color: Color {
        switch pressure {
        case .normal: .green
        case .warning: .orange
        case .critical: .red
        }
    }
}
