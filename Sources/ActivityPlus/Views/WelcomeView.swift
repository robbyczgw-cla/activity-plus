import ActivityCore
import ServiceManagement
import SwiftUI

/// First launch: pick a menu bar, decide about alerts, learn the two ways in. Every choice can be changed in Settings.
struct WelcomeView: View {
    static let pendingKey = "welcomePending"

    /// True on a Mac that never ran Activity+. Must be asked before anything stores its defaults.
    static func markIfFirstLaunch() {
        let defaults = UserDefaults.standard
        guard !SnapshotRunner.isActive, defaults.object(forKey: pendingKey) == nil else { return }
        let isNew = defaults.object(forKey: MenuBarItemStore.key) == nil && defaults.object(forKey: "menuBarStyle") == nil
        defaults.set(isNew, forKey: pendingKey)
    }
    static var isPending: Bool { UserDefaults.standard.bool(forKey: pendingKey) }

    @Environment(Monitor.self) private var monitor
    @Environment(AppServices.self) private var services
    let close: () -> Void
    @State private var step: Int
    /// nil keeps the current menu bar, so reopening the welcome never replaces someone's own setup.
    @State private var preset: MenuBarItemConfig.Preset?
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled

    init(step: Int = 0, close: @escaping () -> Void) {
        self.close = close
        _step = State(initialValue: step)
        _preset = State(initialValue: Self.isPending ? .minimal : nil)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Group {
                switch step {
                case 0: menuBar
                case 1: alerts
                default: ready
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            HStack {
                Text("Step \(step + 1) of 3").font(.callout).foregroundStyle(.secondary)
                Spacer()
                if step > 0 { Button("Back") { step -= 1 } }
                Button(step < 2 ? "Continue" : "Open the Overview", action: advance)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(28)
        .frame(width: 560, height: 470)
        .interactiveDismissDisabled(Self.isPending)
        .onExitCommand { if !Self.isPending { close() } }
    }

    private func heading(_ title: LocalizedStringKey, _ text: LocalizedStringKey) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.title.weight(.semibold)).accessibilityAddTraits(.isHeader)
            Text(text).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .padding(.bottom, 20)
    }

    private var menuBar: some View {
        VStack(alignment: .leading, spacing: 8) {
            heading("What should the menu bar show?", "These are your Mac's readings right now. Clicking one opens the details.")
            ForEach(MenuBarItemConfig.Preset.allCases) { option in
                Button { preset = option } label: {
                    HStack(spacing: 12) {
                        Image(systemName: preset == option ? "largecircle.fill.circle" : "circle")
                            .foregroundStyle(preset == option ? Color.accentColor : .secondary)
                        Text(option.title).lineLimit(2).multilineTextAlignment(.leading)
                        Spacer(minLength: 12)
                        HStack(spacing: 9) {
                            ForEach(option.items.prefix(5)) { item in
                                MenuBarWidget(config: item, reading: ModuleReading.read(item, monitor: monitor, services: services), ink: .primary)
                            }
                            if option.items.count > 5 { Text(verbatim: "+\(option.items.count - 5)").font(.callout).foregroundStyle(.secondary).fixedSize() }
                        }
                    }
                    .padding(.horizontal, 14).frame(minHeight: 50)
                    .background(preset == option ? Color.accentColor.opacity(0.12) : Color.primary.opacity(0.04),
                                in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(preset == option ? .isSelected : [])
            }
        }
    }

    private var alerts: some View {
        @Bindable var services = services
        return VStack(alignment: .leading, spacing: 18) {
            heading("When should Activity+ speak up?", "It stays quiet unless something needs you. macOS asks once whether notifications are allowed.")
            Toggle(isOn: $services.alertSettings.enabled) {
                label("Warn me about problems", "An app that keeps the CPU busy, grows in memory or stops responding, and when memory or disk space runs out.")
            }
            Toggle(isOn: $launchAtLogin) {
                label("Open at login", "History, weekly report and alerts only cover the time Activity+ runs.")
            }
            Text("All readings stay on this Mac.").font(.callout).foregroundStyle(.secondary)
        }
        .toggleStyle(.switch)
    }

    private func label(_ title: LocalizedStringKey, _ note: LocalizedStringKey) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).fontWeight(.medium)
            Text(note).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var ready: some View {
        VStack(alignment: .leading, spacing: 18) {
            heading("Ready", "Three things worth knowing:")
            tip("command", "Press ⌘K to find anything", "Pages, apps and actions, by name.")
            tip("cursorarrow.motionlines", "Point at the curves on the Overview", "All readings share one time axis, so you see what happened at the same moment.")
            tip("stethoscope", "Mac feels slow?", "“\(slowPage)” names the cause and what helps.")
        }
    }

    private var slowPage: String { SidebarItem.pages.first { $0.item == .diagnosis }?.localizedTitle ?? "" }

    private func tip(_ symbol: String, _ title: LocalizedStringKey, _ note: LocalizedStringKey) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: symbol).font(.title2).foregroundStyle(.tint).frame(width: 30)
            label(title, note)
        }
    }

    private func advance() {
        switch step {
        case 0:
            if let preset { MenuBarItemStore.save(preset.items) }
        case 1:
            if services.alertSettings.enabled { NotificationHandler.shared.requestPermission() }
            let isOn = SMAppService.mainApp.status == .enabled
            if launchAtLogin != isOn {
                do {
                    if launchAtLogin { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                } catch { launchAtLogin = isOn }
            }
        default:
            UserDefaults.standard.set(false, forKey: Self.pendingKey)
            services.requestedPage = "overview"
            close()
            return
        }
        step += 1
    }
}
