import ActivityCore
import SwiftUI

/// Live tree of connected USB and Thunderbolt buses, hubs, docks, and devices.
/// Refreshes on appear and on demand — never polls in the background.
struct USBTopologyCard: View {
    @Environment(\.density) private var density
    @State private var snapshot: USBTopology.Snapshot?
    @State private var loading = false
    @State private var showInternal = false

    var body: some View {
        let visibleBuses = snapshot?.filtered(includeInternal: showInternal) ?? []
        let count = snapshot?.deviceCount(includeInternal: showInternal) ?? 0
        Card {
            HStack(spacing: density.space(8)) {
                CardHeader(
                    title: "USB & Thunderbolt",
                    systemImage: "cable.connector",
                    tint: .orange,
                    trailing: trailingText(count: count)
                )
            }
            HStack(spacing: density.space(12)) {
                Toggle("Show internal devices", isOn: $showInternal)
                    .toggleStyle(.switch)
                    .controlSize(.mini)
                    .appFont(.caption)
                Spacer()
                Button {
                    refresh()
                } label: {
                    Label(loading ? "Refreshing…" : "Refresh", systemImage: "arrow.clockwise")
                        .appFont(.caption)
                }
                .buttonStyle(.borderless)
                .disabled(loading)
            }
            if let snapshot {
                if visibleBuses.isEmpty {
                    VStack(alignment: .leading, spacing: density.space(4)) {
                        Text("No external USB or Thunderbolt devices connected.")
                            .appFont(.callout)
                            .foregroundStyle(.secondary)
                        let summary = idleBusSummary(snapshot)
                        if !summary.isEmpty {
                            Text(summary)
                                .appFont(.caption)
                                .foregroundStyle(.tertiary)
                        }
                    }
                    .padding(.vertical, density.space(2))
                } else {
                    VStack(alignment: .leading, spacing: density.space(6)) {
                        ForEach(visibleBuses) { bus in
                            USBTopologyNodeRow(node: bus, depth: 0)
                        }
                    }
                }
            } else {
                Text("Reading connected buses…")
                    .appFont(.callout)
                    .foregroundStyle(.secondary)
            }
        }
        .task {
            if snapshot == nil { await load() }
        }
    }

    private func trailingText(count: Int) -> String? {
        guard snapshot != nil else { return loading ? String(localized: "reading…") : nil }
        if count == 0 { return String(localized: "idle") }
        return String(localized: "\(count) devices")
    }

    private func idleBusSummary(_ snapshot: USBTopology.Snapshot) -> String {
        var parts: [String] = []
        if snapshot.usbBusCount > 0 { parts.append("\(snapshot.usbBusCount) USB") }
        if snapshot.thunderboltBusCount > 0 { parts.append("\(snapshot.thunderboltBusCount) Thunderbolt") }
        guard !parts.isEmpty else { return "" }
        let summary = parts.joined(separator: " · ")
        return String(localized: "\(summary) buses ready. Turn on Show internal devices to inspect built-in controllers.")
    }

    private func refresh() {
        Task { await load() }
    }

    private func load() async {
        guard !loading else { return }
        loading = true
        let result = await Task.detached(priority: .utility) { USBTopology.read() }.value
        snapshot = result
        loading = false
    }
}

private struct USBTopologyNodeRow: View {
    @Environment(\.density) private var density
    let node: USBTopology.Node
    let depth: Int

    var body: some View {
        VStack(alignment: .leading, spacing: density.space(4)) {
            HStack(alignment: .center, spacing: density.space(8)) {
                if depth > 0 {
                    HStack(spacing: 0) {
                        Spacer().frame(width: CGFloat(depth - 1) * 18)
                        Rectangle()
                            .fill(.quaternary)
                            .frame(width: 1.5, height: 18)
                            .padding(.horizontal, 8)
                    }
                }
                Image(systemName: symbol)
                    .foregroundStyle(iconTint)
                    .frame(width: 16)
                    .appFont(.callout)
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: density.space(6)) {
                        Text(node.name)
                            .appFont(node.kind == .bus ? .callout : .callout, weight: node.kind == .bus ? .semibold : .medium)
                            .lineLimit(1)
                        if let vendor = node.vendor, !vendor.isEmpty, node.kind != .bus {
                            Text(vendor)
                                .appFont(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                    if node.isBottlenecked, let reason = node.bottleneckReason {
                        Label(reason, systemImage: "exclamationmark.triangle.fill")
                            .appFont(.caption2, weight: .medium)
                            .foregroundStyle(.orange)
                    }
                }
                Spacer(minLength: density.space(8))
                HStack(spacing: density.space(6)) {
                    if node.isBottlenecked {
                        Text("Slow link")
                            .appFont(.caption2, weight: .semibold)
                            .foregroundStyle(.orange)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.orange.opacity(0.16), in: Capsule())
                    }
                    if let currentMA = node.currentDrawMA {
                        Text("\(currentMA) mA")
                            .appFont(.caption, monospacedDigit: true)
                            .foregroundStyle(.secondary)
                    } else if node.kind == .bus, let availMA = node.powerAvailableMA {
                        Text("≤ \(availMA) mA")
                            .appFont(.caption, monospacedDigit: true)
                            .foregroundStyle(.tertiary)
                    }
                    Text(speedBadge)
                        .appFont(.caption, monospacedDigit: true)
                        .foregroundStyle(node.kind == .bus ? .secondary : .primary)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(badgeBackground, in: Capsule())
                }
            }
            .padding(.vertical, 1)

            ForEach(node.children) { child in
                USBTopologyNodeRow(node: child, depth: depth + 1)
            }
        }
    }

    private var symbol: String {
        switch (node.kind, node.transport) {
        case (.bus, .thunderbolt): "bolt.horizontal.fill"
        case (.bus, .usb): "cable.connector"
        case (.hub, _): "point.3.connected.trianglepath.dotted"
        case (.device, .thunderbolt): "bolt.fill"
        case (.device, .usb): "externaldrive.connected.to.line.below"
        }
    }

    private var iconTint: Color {
        if node.isBottlenecked { return .orange }
        switch node.transport {
        case .thunderbolt: return .blue
        case .usb: return node.kind == .bus ? .secondary : .orange
        }
    }

    private var badgeBackground: Color {
        if node.isBottlenecked { return Color.orange.opacity(0.15) }
        return node.transport == .thunderbolt ? Color.blue.opacity(0.12) : Color.secondary.opacity(0.12)
    }

    private var speedBadge: String {
        if let speed = node.linkSpeedMbps {
            let formatted = USBTopology.formatSpeed(mbps: speed)
            if node.protocolLabel.contains(formatted) {
                return node.protocolLabel
            }
            return "\(node.protocolLabel) · \(formatted)"
        }
        return node.protocolLabel
    }
}
