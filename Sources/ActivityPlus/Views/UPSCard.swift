import ActivityCore
import SwiftUI

/// Dedicated status card for connected external USB/HID UPS units, kept strictly separate
/// from the MacBook's internal battery. Only rendered when at least one UPS is attached.
struct UPSCard: View {
    @Environment(\.density) private var density
    let devices: [UPSStatus]

    var body: some View {
        ForEach(devices) { ups in
            Card {
                CardHeader(
                    title: "UPS",
                    systemImage: symbol(for: ups),
                    tint: tint(for: ups),
                    trailing: stateLabel(for: ups)
                )
                HStack(alignment: .firstTextBaseline, spacing: density.space(12)) {
                    BigNumber(text: Format.percent(ups.chargePercent), size: 34)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(ups.name)
                            .appFont(.callout, weight: .medium)
                        if let transport = ups.transport {
                            Text(transport)
                                .appFont(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                }
                UsageBar(fraction: ups.chargePercent / 100, tint: tint(for: ups))
                if ups.isOnBattery {
                    Label("Running on UPS battery backup", systemImage: "exclamationmark.triangle.fill")
                        .appFont(.callout, weight: .medium)
                        .foregroundStyle(.orange)
                }
                StatLine(label: "Power source", value: stateLabel(for: ups), tint: tint(for: ups))
                if let mins = ups.timeToEmptyMinutes {
                    StatLine(label: "Time to empty", value: Format.duration(TimeInterval(mins * 60)))
                }
                if ups.isCharging, let mins = ups.timeToFullMinutes {
                    StatLine(label: "Time to full", value: Format.duration(TimeInterval(mins * 60)))
                }
                if let load = ups.loadPercent {
                    StatLine(label: "Load", value: Format.percent(load))
                }
                if let watts = ups.outputWatts {
                    StatLine(label: "Output power", value: Format.watts(watts))
                }
                if let voltage = ups.voltage {
                    StatLine(label: "Voltage", value: String(format: "%.1f V", locale: Format.locale, voltage))
                }
                if let health = ups.batteryHealth {
                    StatLine(label: "Battery health", value: health)
                }
            }
        }
    }

    private func symbol(for ups: UPSStatus) -> String {
        if ups.isOnBattery { return "bolt.batteryblock.fill" }
        return ups.isCharging ? "battery.100percent.bolt" : "bolt.batteryblock"
    }

    private func tint(for ups: UPSStatus) -> Color {
        if ups.isOnBattery { return ups.chargePercent < 25 ? .red : .orange }
        if ups.chargePercent < 20 { return .red }
        return .green
    }

    private func stateLabel(for ups: UPSStatus) -> String {
        switch ups.powerState {
        case .acPower:
            return ups.isCharging ? String(localized: "AC Power · Charging") : String(localized: "AC Power")
        case .batteryPower:
            return String(localized: "Battery Power")
        case .offLine:
            return String(localized: "Off Line")
        case .unknown:
            return String(localized: "Unknown")
        }
    }
}
