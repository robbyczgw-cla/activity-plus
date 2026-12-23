import ActivityCore
import SwiftUI

struct DiagnosisView: View {
    @Environment(\.density) private var density
    @Environment(Monitor.self) private var monitor
    @Environment(AppServices.self) private var services
    @Binding var selection: SidebarItem?
    @State private var diagnosis: Diagnosis?
    @State private var iCloud: ICloudStatus?
    @State private var pendingQuit: AppGroup?
    @State private var confirmRestart = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: density.stack) {
                if let diagnosis {
                    verdict(diagnosis)
                    ForEach(diagnosis.findings) { finding in
                        FindingCard(finding: finding) { perform($0) }
                    }
                    SpotlightCard()
                    ICloudCard()
                    CrashesCard()
                    SlowMomentsCard { HistoryFocus.pending = $0; selection = .history }
                    AppStopsCard()
                } else {
                    ProgressView("Looking at your Mac…").frame(maxWidth: .infinity, minHeight: 200)
                }
            }
            .padding(density.page)
        }
        .navigationTitle("Why is my Mac slow?")
        .task {
            if services.startupScannedAt == nil { services.scanStartupItems() }
            // The first samples have no history yet; give it a moment before the first verdict.
            if monitor.history.cpu.values.count < 3 { try? await Task.sleep(for: .seconds(4)) }
            await CrashStore.shared.refresh()
            run()
        }
        .confirmationDialog("Quit \(pendingQuit?.name ?? "")?", isPresented: Binding(get: { pendingQuit != nil }, set: { if !$0 { pendingQuit = nil } }), presenting: pendingQuit) { app in
            Button("Quit", role: .destructive) {
                ProcessActions.quit(app, force: false)
                DispatchQueue.main.asyncAfter(deadline: .now() + 3) { run() }
            }
            Button("Cancel", role: .cancel) {}
        } message: { app in
            Text("\(app.processes.count) processes will close. The app can ask you to save first.")
        }
        .confirmationDialog("Restart your Mac?", isPresented: $confirmRestart) {
            Button("Restart", role: .destructive) {
                NSAppleScript(source: "tell application \"System Events\" to restart")?.executeAndReturnError(nil)
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Apps are asked to quit first, so you can save open documents.")
        }
    }

    private func verdict(_ d: Diagnosis) -> some View {
        HStack(alignment: .top, spacing: 16) {
            Image(systemName: Self.symbol(d.severity))
                .appFont(size: 44)
                .foregroundStyle(Self.color(d.severity))
            VStack(alignment: .leading, spacing: 6) {
                Text(d.headline).appFont(.title2, weight: .semibold)
                Text(d.summary).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                HStack {
                    Text("Checked \(d.date.formatted(date: .omitted, time: .shortened))").appFont(.caption).foregroundStyle(.tertiary)
                    Button("Check again", action: run).buttonStyle(.link).appFont(.caption)
                }
            }
            Spacer()
        }
        .padding(density.page)
        .background(Self.color(d.severity).opacity(0.08), in: RoundedRectangle(cornerRadius: 16))
    }

    private func run() {
        buildDiagnosis()
        Task {
            // brctl can take several seconds, so the verdict is shown first and the iCloud finding is added when it arrives.
            iCloud = await Task.detached(priority: .utility) { ICloudStatus.read() }.value
            buildDiagnosis()
        }
    }

    private func buildDiagnosis() {
        var input = DiagnosisInput.current(slowUSB: USBLinkCheck.slowStorage())
        input.iCloud = iCloud
        withAnimation(.snappy) { diagnosis = Diagnostician.diagnose(input) }
    }

    private func perform(_ action: Diagnosis.Action) {
        switch action {
        case .quitApp(let id, _):
            pendingQuit = monitor.snapshot.apps.first { $0.id == id }
        case .openStorage: selection = .storage
        case .openStartupItems: selection = .startup
        case .openProjects: selection = .projects
        case .restartMac: confirmRestart = true
        case .openBatterySettings:
            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Battery-Settings.extension")!)
        }
    }

    static func symbol(_ severity: Diagnosis.Severity) -> String {
        switch severity {
        case .ok: "checkmark.seal.fill"
        case .info: "info.circle.fill"
        case .warning: "exclamationmark.triangle.fill"
        case .critical: "exclamationmark.octagon.fill"
        }
    }

    static func color(_ severity: Diagnosis.Severity) -> Color {
        switch severity {
        case .ok: .green
        case .info: .blue
        case .warning: .orange
        case .critical: .red
        }
    }
}

private struct FindingCard: View {
    let finding: Diagnosis.Finding
    let perform: (Diagnosis.Action) -> Void

    var body: some View {
        Card {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: DiagnosisView.symbol(finding.severity))
                    .foregroundStyle(DiagnosisView.color(finding.severity))
                    .appFont(.title3)
                VStack(alignment: .leading, spacing: 6) {
                    Text(finding.title).appFont(.headline)
                    Text(finding.detail).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    if !finding.evidence.isEmpty {
                        VStack(alignment: .leading, spacing: 2) {
                            ForEach(finding.evidence, id: \.self) { line in
                                Text("· " + line).appFont(.callout).monospacedDigit()
                            }
                        }
                        .padding(.top, 2)
                    }
                }
                Spacer()
                if let action = finding.action {
                    Button(title(action)) { perform(action) }
                }
            }
        }
    }

    private func title(_ action: Diagnosis.Action) -> String {
        switch action {
        case .quitApp(_, let name): String(localized: "Quit \(name)…")
        case .openStorage: String(localized: "Free up space")
        case .openStartupItems: String(localized: "Review")
        case .openProjects: String(localized: "Show servers")
        case .restartMac: String(localized: "Restart…")
        case .openBatterySettings: String(localized: "Battery settings")
        }
    }
}

extension DiagnosisInput {
    /// Everything known right now. The Overview's verdict and "Why Is It Slow?" share it, so they
    /// agree; the page only adds iCloud, which takes seconds to read.
    @MainActor static func current(slowUSB: [USBLinkCheck.SlowLink]) -> DiagnosisInput {
        var input = DiagnosisInput(
            snapshot: Monitor.shared.snapshot,
            recentCPU: Monitor.shared.history.cpu.values,
            recentAppCPU: Monitor.shared.history.appCPU.mapValues(\.values)
        )
        if AppServices.shared.startupScannedAt != nil {
            input.startupItemCount = AppServices.shared.startupItems.filter { !$0.isApple }.count
        }
        let idle = AppServices.shared.projects.projects.flatMap(\.servers).filter { $0.isIdle() }
        input.idleServers = (idle.count, idle.reduce(0) { $0 + $1.memory })
        input.slowUSB = slowUSB
        input.crashSummaries = CrashStore.shared.summaries
        input.spotlightCardShown = true
        return input
    }
}
