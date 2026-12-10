import ActivityCore
import SwiftUI

/// Live view of active macOS power assertions ("What is keeping your Mac awake right now?").
/// Polls every 5 seconds only while visible; cancelled automatically when SleepView closes.
struct SleepAssertionsCard: View {
    @Environment(\.density) private var density
    @State private var snapshot: SleepAssertionsSnapshot?
    @State private var showBackground = false

    var body: some View {
        Card {
            CardHeader(title: "Keeping your Mac awake right now", systemImage: "cup.and.saucer",
                       tint: headerTint, trailing: trailingLabel)

            if let snapshot {
                if snapshot.sleepBlockers.isEmpty {
                    HStack(spacing: density.space(8)) {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                        VStack(alignment: .leading, spacing: 1) {
                            Text("Nothing is keeping your Mac awake")
                                .appFont(.callout, weight: .medium)
                            Text("Your Mac can sleep when idle.")
                                .appFont(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                } else {
                    statusPills(snapshot)
                    VStack(alignment: .leading, spacing: density.space(8)) {
                        ForEach(snapshot.sleepBlockers) { assertion in
                            assertionRow(assertion)
                        }
                    }
                }

                if !snapshot.backgroundAssertions.isEmpty {
                    Divider()
                    DisclosureGroup(isExpanded: $showBackground) {
                        VStack(alignment: .leading, spacing: density.space(6)) {
                            ForEach(snapshot.backgroundAssertions) { assertion in
                                assertionRow(assertion, subtle: true)
                            }
                        }
                        .padding(.top, density.space(4))
                    } label: {
                        Text("Background assertions (\(snapshot.backgroundAssertions.count))")
                            .appFont(.caption, weight: .medium)
                            .foregroundStyle(.secondary)
                    }
                }
            } else {
                Text("Checking active power assertions…")
                    .appFont(.callout)
                    .foregroundStyle(.secondary)
            }
        }
        .task {
            while !Task.isCancelled {
                let latest = await Task.detached(priority: .utility) {
                    SleepAssertions.read()
                }.value
                if Task.isCancelled { break }
                snapshot = latest
                try? await Task.sleep(for: .seconds(5))
            }
        }
    }

    private var headerTint: Color {
        guard let snapshot else { return .orange }
        return snapshot.isPreventingSleep ? .orange : .green
    }

    private var trailingLabel: String {
        guard let snapshot else { return String(localized: "checking…") }
        let count = snapshot.sleepBlockers.count
        if count == 0 { return String(localized: "Live · idle allowed") }
        return String(localized: "Live · \(count) active")
    }

    @ViewBuilder
    private func statusPills(_ snapshot: SleepAssertionsSnapshot) -> some View {
        HStack(spacing: density.space(6)) {
            if snapshot.isPreventingDisplaySleep {
                pill(title: "Display sleep blocked", symbol: "display", tint: .orange)
            }
            if snapshot.isPreventingSystemSleep {
                pill(title: "System sleep blocked", symbol: "moon.zzz", tint: .orange)
            }
        }
    }

    private func pill(title: LocalizedStringKey, symbol: String, tint: Color) -> some View {
        Label(title, systemImage: symbol)
            .appFont(.caption, weight: .medium)
            .foregroundStyle(tint)
            .padding(.horizontal, density.space(8))
            .padding(.vertical, density.space(3))
            .background(tint.opacity(0.12), in: Capsule())
    }

    private func assertionRow(_ assertion: SleepAssertion, subtle: Bool = false) -> some View {
        HStack(alignment: .top, spacing: density.space(10)) {
            Image(systemName: symbol(for: assertion))
                .appFont(.callout)
                .frame(width: 20)
                .foregroundStyle(subtle ? Color.secondary : Color.orange)
                .padding(.top, 1)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(assertion.appName)
                        .appFont(.callout, weight: subtle ? .regular : .medium)
                        .lineLimit(1)
                    if assertion.appName != assertion.processName {
                        Text(assertion.processName)
                            .appFont(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                if !assertion.assertionName.isEmpty {
                    Text(assertion.assertionName)
                        .appFont(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }

            Spacer(minLength: 8)

            VStack(alignment: .trailing, spacing: 2) {
                Text(assertion.plainType)
                    .appFont(.caption)
                    .foregroundStyle(subtle ? .tertiary : .secondary)
                Text(durationText(assertion.durationSeconds))
                    .appFont(.caption, monospacedDigit: true)
                    .foregroundStyle(.tertiary)
            }
        }
    }

    private func symbol(for assertion: SleepAssertion) -> String {
        switch assertion.category {
        case .displaySleep: "display"
        case .systemSleep: "moon.zzz"
        case .background:
            assertion.assertionType == "ExternalMedia" ? "externaldrive" : "gearshape"
        }
    }

    private func durationText(_ seconds: TimeInterval) -> String {
        if seconds < 60 { return Format.elapsed(seconds) }
        if seconds < 86_400 { return Format.elapsed(seconds) }
        return Format.duration(seconds)
    }
}
