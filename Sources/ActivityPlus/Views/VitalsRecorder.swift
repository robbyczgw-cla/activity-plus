import ActivityCore
import SwiftUI

/// One line of the Overview: a reading, its last ten minutes and two supporting figures.
struct VitalsLane: Identifiable {
    let id: String
    let page: SidebarItem
    let title: String
    let symbol: String
    let tint: Color
    let values: [Double]
    /// Top of the scale; nil fits the scale to the data.
    var top: Double?
    let current: String
    /// Formats a past value for the crosshair.
    let format: (Double) -> String
    let details: [(label: String, value: String)]
}

/// The Overview's instrument: every reading on one shared time axis, like a multi-channel recorder.
/// Pointing at a moment shows what every channel read at that moment.
struct VitalsRecorder: View {
    let lanes: [VitalsLane]
    /// Sample times (seconds since the reference date), newest last; the interval changes in the background.
    let times: [Double]
    let open: (SidebarItem) -> Void

    /// 0 = oldest … 1 = now. ACTIVITYPLUS_POINTER=0.4 shows the crosshair in snapshot runs.
    @State private var pointer = SnapshotRunner.isActive ? ProcessInfo.processInfo.environment["ACTIVITYPLUS_POINTER"].flatMap(Double.init) : nil
    /// In a narrow window the supporting figures give their place to the curves.
    @State private var wide = true
    @Environment(\.density) private var density
    @Environment(\.uiScale) private var uiScale

    private var slots: Int { max(times.count, 2) }
    private var pointedOffset: Int? { pointer.map { Int(((1 - $0) * Double(slots - 1)).rounded()) } }

    var body: some View {
        VStack(spacing: 0) {
            ForEach(lanes) { lane in
                LaneRow(lane: lane, slots: slots, offset: pointedOffset, showsDetails: wide, pointer: $pointer) { open(lane.page) }
                Divider().opacity(0.5)
            }
            axis
        }
        .padding(.horizontal, 6)
        .padding(.top, 4)
        .onGeometryChange(for: Bool.self) { [uiScale] in $0.size.width >= 700 * uiScale } action: { wide = $0 }
        .background(Color.cardFill, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(.separator.opacity(0.5)))
    }

    private var axis: some View {
        HStack(spacing: LaneRow.gap) {
            Color.clear.frame(width: LaneRow.nameWidth * uiScale, height: 1)
            Color.clear.frame(width: LaneRow.valueWidth * uiScale, height: 1)
            HStack {
                Text(clock(slots - 1))
                Spacer()
                if let offset = pointedOffset {
                    Text(clock(offset)).fontWeight(.semibold).foregroundStyle(.primary)
                    Spacer()
                }
                Text("Now")
            }
            if wide { Color.clear.frame(width: LaneRow.detailWidth * uiScale, height: 1) }
        }
        .appFont(.caption, monospacedDigit: true)
        .lineLimit(1).fixedSize(horizontal: false, vertical: true)
        .foregroundStyle(.secondary)
        .padding(.horizontal, 10)
        .padding(.vertical, density.space(7))
        .accessibilityHidden(true)
    }

    private func clock(_ offset: Int) -> String {
        guard offset >= 0, offset < times.count else { return "" }
        return Date(timeIntervalSinceReferenceDate: times[times.count - 1 - offset]).formatted(date: .omitted, time: .standard)
    }
}

private struct LaneRow: View {
    static let nameWidth: CGFloat = 122, valueWidth: CGFloat = 92, detailWidth: CGFloat = 168, gap: CGFloat = 14

    let lane: VitalsLane
    let slots: Int
    let offset: Int?
    let showsDetails: Bool
    @Binding var pointer: Double?
    let open: () -> Void
    @State private var hovering = false
    @Environment(\.density) private var density
    @Environment(\.uiScale) private var uiScale

    private var past: Double? {
        guard let offset, offset < lane.values.count else { return nil }
        return lane.values[lane.values.count - 1 - offset]
    }

    var body: some View {
        Button(action: open) {
            HStack(spacing: Self.gap) {
                HStack(spacing: 8) {
                    Image(systemName: lane.symbol).foregroundStyle(lane.tint).frame(width: 22 * uiScale)
                    Text(lane.title).fontWeight(.medium).lineLimit(1).minimumScaleFactor(0.8)
                    Spacer(minLength: 0)
                }
                .frame(width: Self.nameWidth * uiScale)
                BigNumber(text: offset == nil ? lane.current : past.map(lane.format) ?? "–", size: 21)
                    .frame(width: Self.valueWidth * uiScale, alignment: .leading)
                curve
                if showsDetails {
                    VStack(spacing: 3) {
                        ForEach(lane.details.prefix(2), id: \.label) { detail in
                            HStack(spacing: 6) {
                                Text(detail.label).foregroundStyle(.secondary).lineLimit(1)
                                Spacer(minLength: 4)
                                Text(detail.value).monospacedDigit().lineLimit(1).layoutPriority(1)
                            }
                        }
                    }
                    .appFont(.caption)
                    .frame(width: Self.detailWidth * uiScale)
                }
            }
            .padding(.horizontal, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .background(hovering ? Color.primary.opacity(0.04) : .clear, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .onHover { hovering = $0 }
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel(lane.title)
        .accessibilityValue(([lane.current] + lane.details.map { "\($0.label) \($0.value)" }).joined(separator: ", "))
        .accessibilityAction(.default, open)
    }

    private var curve: some View {
        GeometryReader { proxy in
            Sparkline(values: lane.values, tint: lane.tint, maxValue: lane.top, slots: slots)
                .padding(.vertical, density.space(8))
                .overlay(alignment: .leading) {
                    if let offset {
                        // Snapped to the sample, so line and figure always agree.
                        Rectangle().fill(Color.primary.opacity(0.45)).frame(width: 1)
                            .offset(x: proxy.size.width * (1 - CGFloat(offset) / CGFloat(slots - 1)) - 0.5)
                    }
                }
                .contentShape(Rectangle())
                .onContinuousHover { phase in
                    switch phase {
                    case .active(let point): pointer = min(1, max(0, point.x / max(proxy.size.width, 1)))
                    case .ended: pointer = nil
                    }
                }
        }
        .frame(height: density.space(54))
    }
}

/// The Overview's first line: how the Mac is doing, in words. Opens "Why Is It Slow?".
struct VerdictLine: View {
    @Environment(Monitor.self) private var monitor
    let open: () -> Void
    @State private var diagnosis: Diagnosis?

    var body: some View {
        Button(action: open) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                if let d = diagnosis {
                    let calm = d.severity <= .info
                    Image(systemName: calm ? "checkmark.circle.fill" : DiagnosisView.symbol(d.severity))
                        .appFont(.title2).foregroundStyle(calm ? .green : DiagnosisView.color(d.severity))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(d.headline).appFont(.title2, weight: .semibold)
                        Text(calm ? d.summary : d.findings.first?.title ?? d.summary).foregroundStyle(.secondary)
                    }
                } else {
                    Text("Looking at your Mac…").appFont(.title2, weight: .semibold).foregroundStyle(.secondary)
                }
                Spacer()
                Text("\(SystemSampler.chipName), up \(Format.duration(monitor.snapshot.uptime))")
                    .appFont(.caption).foregroundStyle(.secondary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Why Is It Slow?")
        .task { if !CrashStore.shared.loaded { await CrashStore.shared.refresh() } }
        // The first samples count one by one so the verdict is there quickly, then every fifth is enough.
        .task(id: monitor.sampleCount < 5 ? monitor.sampleCount : 5 + monitor.sampleCount / 5) {
            guard monitor.history.cpu.values.count >= 2 else { return }
            let slowUSB = await Task.detached(priority: .utility) { USBLinkCheck.slowStorage() }.value
            diagnosis = Diagnostician.diagnose(.current(slowUSB: slowUSB))
        }
    }
}
