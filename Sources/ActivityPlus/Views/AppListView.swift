import ActivityCore
import SwiftUI

/// Apps sorted by one metric; each expands into its processes. Quit and force quit always ask first.
struct AppListView: View {
    @Environment(Monitor.self) private var monitor
    let metric: Metric
    var searchText: String = ""
    var limit: Int?

    @AppStorage("showSystemProcesses") private var showSystem = true
    @State private var expanded: Set<String> = []
    @State private var pendingQuit: QuitRequest?
    @State private var errorMessage: String?

    struct QuitRequest: Identifiable {
        enum Target { case app(AppGroup), process(ProcessSample) }
        let target: Target
        let force: Bool
        var id: String {
            switch target {
            case .app(let app): "app-\(app.id)-\(force)"
            case .process(let process): "pid-\(process.pid)-\(force)"
            }
        }
        var title: String {
            let name = switch target {
            case .app(let app): app.name
            case .process(let process): process.name
            }
            return force ? String(localized: "Force quit \(name)?") : String(localized: "Quit \(name)?")
        }
        var message: String {
            switch target {
            case .app(let app):
                let count = app.processes.count
                let base = String(localized: "\(count) processes will close.")
                return force ? base + String(localized: " Unsaved changes will be lost.") : base
            case .process(let process):
                return String(localized: "Process \(String(process.pid)) will close.") + (force ? String(localized: " Unsaved changes will be lost.") : "")
            }
        }
    }

    private var apps: [AppGroup] {
        var list = monitor.snapshot.apps
        if !showSystem { list.removeAll { $0.kind == .system } }
        if !searchText.isEmpty {
            list = list.filter { app in
                app.name.localizedCaseInsensitiveContains(searchText)
                    || app.processes.contains { $0.name.localizedCaseInsensitiveContains(searchText) || "\($0.pid)" == searchText }
            }
        }
        list.sort { metric.value($0) > metric.value($1) }
        if let limit { return Array(list.prefix(limit)) }
        return list
    }

    var body: some View {
        let scale = metric.scale(in: monitor.snapshot)
        LazyVStack(spacing: 0) {
            ForEach(apps) { app in
                AppRow(app: app, metric: metric, scale: scale, isExpanded: expanded.contains(app.id)) {
                    withAnimation(.snappy) {
                        if expanded.contains(app.id) { expanded.remove(app.id) } else { expanded.insert(app.id) }
                    }
                } onQuit: { force in
                    pendingQuit = QuitRequest(target: .app(app), force: force)
                }
                if expanded.contains(app.id) {
                    ForEach(app.processes.sorted { metric.value($0) > metric.value($1) }) { process in
                        ProcessRow(process: process, metric: metric, scale: scale) { force in
                            pendingQuit = QuitRequest(target: .process(process), force: force)
                        }
                    }
                }
                Divider().opacity(0.4)
            }
        }
        .confirmationDialog(pendingQuit?.title ?? "", isPresented: Binding(
            get: { pendingQuit != nil }, set: { if !$0 { pendingQuit = nil } }
        ), presenting: pendingQuit) { request in
            Button(request.force ? "Force Quit" : "Quit", role: .destructive) { perform(request) }
            Button("Cancel", role: .cancel) {}
        } message: { request in
            Text(request.message)
        }
        .alert("Could not quit", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
            Button("OK") {}
        } message: {
            Text(errorMessage ?? "")
        }
    }

    private func perform(_ request: QuitRequest) {
        let outcome: ProcessActions.Outcome
        switch request.target {
        case .app(let app): outcome = ProcessActions.quit(app, force: request.force)
        case .process(let process): outcome = ProcessActions.quit(process, force: request.force)
        }
        if case .denied(let message) = outcome { errorMessage = message }
    }
}

private struct AppRow: View {
    let app: AppGroup
    let metric: Metric
    let scale: Double
    let isExpanded: Bool
    let toggle: () -> Void
    let onQuit: (Bool) -> Void
    @State private var hovering = false
    @Environment(\.density) private var density
    @Environment(\.uiScale) private var uiScale

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "chevron.right")
                .appFont(.caption, weight: .semibold)
                .foregroundStyle(.tertiary)
                .rotationEffect(.degrees(isExpanded ? 90 : 0))
                .frame(width: 12)
            AppIconView(app: app, size: 24 * uiScale)
            VStack(alignment: .leading, spacing: 1) {
                Text(app.name).fontWeight(.medium).lineLimit(1)
                Text(app.processes.count == 1 ? "1 process" : "\(app.processes.count) processes")
                    .appFont(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 12)
            if hovering {
                Button { onQuit(false) } label: { Image(systemName: "xmark.circle.fill") }
                    .buttonStyle(.borderless)
                    .foregroundStyle(.secondary)
                    .help(String(localized: "Quit \(app.name)…"))
            }
            UsageBar(fraction: metric.value(app) / scale, tint: metric.tint)
                .frame(width: 90)
            Text(metric.format(metric.value(app)))
                .monospacedDigit()
                .frame(width: 84 * uiScale, alignment: .trailing)
        }
        .padding(.vertical, density.space(7))
        .padding(.horizontal, 10)
        .contentShape(Rectangle())
        .background(hovering ? Color.primary.opacity(0.04) : .clear, in: RoundedRectangle(cornerRadius: 8))
        .onHover { hovering = $0 }
        .onTapGesture(perform: toggle)
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel(app.name)
        .accessibilityValue("\(metric.title) \(metric.format(metric.value(app)))")
        .accessibilityHint(isExpanded ? String(localized: "Hides the processes") : String(localized: "Shows the processes"))
        .accessibilityAction(.default, toggle)
        .accessibilityAction(named: Text("Quit \(app.name)…")) { onQuit(false) }
        .contextMenu {
            Button("Quit \(app.name)…") { onQuit(false) }
            Button("Force Quit \(app.name)…") { onQuit(true) }
            Divider()
            if let path = app.bundlePath ?? app.processes.first?.path {
                Button("Show in Finder") { ProcessActions.reveal(path) }
            }
            Button("Copy Name") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(app.name, forType: .string)
            }
        }
    }
}

private struct ProcessRow: View {
    let process: ProcessSample
    let metric: Metric
    let scale: Double
    let onQuit: (Bool) -> Void
    @State private var inspecting = false
    @Environment(\.density) private var density
    @Environment(\.uiScale) private var uiScale
    @State private var confirmPause = false

    var body: some View {
        HStack(spacing: 10) {
            Spacer().frame(width: 46)
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) {
                    Text(process.name).lineLimit(1).truncationMode(.middle)
                    if process.isPaused { PausedTag() }
                }
                Text("pid \(process.pid)" + (process.hasDetails ? "" : String(localized: " · limited details")))
                    .appFont(.caption2).foregroundStyle(.tertiary)
            }
            Spacer(minLength: 12)
            UsageBar(fraction: metric.value(process) / scale, tint: metric.tint.opacity(0.7))
                .frame(width: 90)
            Text(metric.format(metric.value(process)))
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .frame(width: 84 * uiScale, alignment: .trailing)
        }
        .appFont(.callout)
        .padding(.vertical, density.space(4))
        .padding(.horizontal, 10)
        .contentShape(Rectangle())
        .onTapGesture(count: 2) { inspecting = true }
        .sheet(isPresented: $inspecting) { ProcessInspectorView(pid: process.pid, name: process.name) }
        .confirmationDialog("Pause \(process.name)?", isPresented: $confirmPause, titleVisibility: .visible) {
            Button("Pause") { pause() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("It stops running until you resume it or it quits. Paused apps don't respond.")
        }
        .contextMenu {
            Button("Inspect…") { inspecting = true }
            Divider()
            if process.isPaused {
                Button("Resume \(process.name)") { ProcessPause.resume(process) }
            } else if ProcessPause.block(process) == nil {
                Button("Pause \(process.name)…") { confirmPause = true }
            }
            Button("Quit Process…") { onQuit(false) }
            Button("Force Quit Process…") { onQuit(true) }
            if let path = process.path {
                Divider()
                Button("Show in Finder") { ProcessActions.reveal(path) }
                Button("Copy Path") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(path, forType: .string)
                }
            }
        }
    }

    private func pause() {
        guard !ProcessPause.pause(process) else { return }
        _ = Confirm.ask(String(localized: "Could not pause \(process.name)"), String(localized: "macOS did not allow Activity+ to pause it (pid \(String(process.pid)))."),
                        button: "OK", cancel: false)
    }
}
