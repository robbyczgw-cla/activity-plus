import ActivityCore
import SwiftUI

/// ⌘K: every page, running app and common action, by name.
struct QuickSearchView: View {
    @Environment(Monitor.self) private var monitor
    @Environment(AppServices.self) private var services
    let close: () -> Void

    private struct Hit: Identifiable {
        enum Icon { case symbol(String), app(AppGroup) }
        let id: String
        let title: String
        let note: String
        let icon: Icon
        var keywords: [String] = []
        let run: () -> Void
    }

    @State private var query = ""
    @State private var selected = 0
    /// Taken once when the search opens: results must not reorder under the pointer with every sample.
    @State private var apps: [AppGroup] = []
    @FocusState private var focused: Bool

    var body: some View {
        let hits = hits
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Go to a page, app or action", text: $query)
                    .textFieldStyle(.plain)
                    .focused($focused)
                    .onSubmit { run(hits) }
                    .onKeyPress(.downArrow) { move(1, in: hits) }
                    .onKeyPress(.upArrow) { move(-1, in: hits) }
                    .onKeyPress(.escape) { close(); return .handled }
            }
            .font(.title3)
            .padding(14)
            Divider()
            if hits.isEmpty {
                Text("Nothing found for “\(query)”").foregroundStyle(.secondary).padding(24)
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(spacing: 1) {
                            ForEach(Array(hits.enumerated()), id: \.element.id) { index, hit in row(hit, isSelected: index == selected) }
                        }
                        .padding(6)
                    }
                    .frame(height: min(CGFloat(hits.count) * 35 + 12, 362))
                    .onChange(of: selected) { _, index in
                        if hits.indices.contains(index) { proxy.scrollTo(hits[index].id) }
                    }
                }
            }
        }
        .frame(width: 540)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(.separator))
        .shadow(color: .black.opacity(0.25), radius: 24, y: 10)
        .onAppear {
            apps = monitor.snapshot.apps.filter { $0.kind != .system }.sorted { $0.cpuPercent > $1.cpuPercent }
            focused = true
        }
        .onChange(of: query) { selected = 0 }
        .accessibilityAddTraits(.isModal)
    }

    private func row(_ hit: Hit, isSelected: Bool) -> some View {
        Button { close(); hit.run() } label: {
            HStack(spacing: 10) {
                switch hit.icon {
                case .symbol(let name): Image(systemName: name).frame(width: 22)
                case .app(let app): AppIconView(app: app, size: 20).frame(width: 22)
                }
                Text(hit.title).lineLimit(1)
                Spacer(minLength: 12)
                Text(hit.note).font(.caption).foregroundStyle(isSelected ? AnyShapeStyle(.white.opacity(0.8)) : AnyShapeStyle(.secondary))
            }
            .foregroundStyle(isSelected ? .white : .primary)
            .padding(.horizontal, 10)
            .frame(height: 34)
            .background(isSelected ? Color.accentColor : .clear, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func move(_ step: Int, in hits: [Hit]) -> KeyPress.Result {
        guard !hits.isEmpty else { return .handled }
        selected = (selected + step + hits.count) % hits.count
        return .handled
    }

    private func run(_ hits: [Hit]) {
        guard hits.indices.contains(selected) else { return }
        close()
        hits[selected].run()
    }

    // MARK: What can be found

    private var hits: [Hit] {
        guard !query.trimmingCharacters(in: .whitespaces).isEmpty else { return pages + actions }
        var everything: [Hit] = pages
        everything += actions
        for app in apps { everything.append(open(app)) }
        for app in apps { everything.append(quit(app)) }
        var ranked: [(hit: Hit, score: Int, order: Int)] = []
        for (order, hit) in everything.enumerated() {
            if let score = QuickSearch.score(query, title: hit.title, keywords: hit.keywords) { ranked.append((hit, score, order)) }
        }
        ranked.sort { $0.score != $1.score ? $0.score > $1.score : $0.order < $1.order }
        return ranked.prefix(30).map(\.hit)
    }

    private var pages: [Hit] {
        SidebarItem.pages.map { page in
            // The English title too: "storage" finds "Speicherplatz".
            Hit(id: "page:" + page.key, title: page.localizedTitle, note: page.section, icon: .symbol(page.icon), keywords: [page.title]) {
                services.requestedPage = page.key
            }
        }
    }

    private var actions: [Hit] {
        let note = String(localized: "Action")
        var list = [
            Hit(id: "settings", title: String(localized: "Settings"), note: note, icon: .symbol("gearshape"), keywords: ["Settings", "Preferences"]) { WindowOpener.openSettings() },
            Hit(id: "settings.menuBar", title: String(localized: "Customize the menu bar"), note: note, icon: .symbol("menubar.rectangle"), keywords: ["Menu bar"]) { WindowOpener.openSettings(tab: "menuBar") },
            Hit(id: "copy", title: String(localized: "Copy Dashboard"), note: note, icon: .symbol("doc.on.doc"), keywords: ["Copy", "Share"]) { ShareCard.copyDashboard() },
            Hit(id: "welcome", title: String(localized: "Welcome to Activity+"), note: note, icon: .symbol("hand.wave"), keywords: ["Setup"]) { services.showsWelcome = true },
        ]
        list.insert(services.recording == nil
            ? Hit(id: "record", title: String(localized: "Start recording"), note: note, icon: .symbol("record.circle"), keywords: ["Record", "Session"]) {
                services.startRecording(name: ""); services.requestedPage = "sessions"
            }
            : Hit(id: "record", title: String(localized: "Stop recording"), note: note, icon: .symbol("stop.circle"), keywords: ["Record", "Session"]) {
                services.stopRecording(); services.requestedPage = "sessions"
            }, at: 0)
        return list
    }

    private func open(_ app: AppGroup) -> Hit {
        Hit(id: "app:" + app.id, title: app.name, note: "\(Format.percent(app.cpuPercent)) · \(Format.memory(app.memory))", icon: .app(app)) {
            services.requestedSearch = app.name
            services.requestedPage = "metric:cpu"
        }
    }

    private func quit(_ app: AppGroup) -> Hit {
        Hit(id: "quit:" + app.id, title: String(localized: "Quit \(app.name)…"), note: String(localized: "Action"), icon: .symbol("xmark.circle")) {
            ProcessActions.confirmAndQuit(app)
        }
    }
}

/// "Go" menu: ⌘K and ⌘1–9 for the first pages of the sidebar.
struct GoCommands: Commands {
    @AppStorage("hiddenPages") private var hiddenPages = ""
    @AppStorage("showsBatteryPage") private var showsBatteryPage = true

    var body: some Commands {
        CommandMenu("Go") {
            Button("Search…") {
                WindowOpener.openMain()
                AppServices.shared.showsQuickSearch.toggle()
            }
            .keyboardShortcut("k")
            Divider()
            ForEach(Array(SidebarItem.sidebarPages(hidden: hiddenPages, hasBattery: showsBatteryPage).prefix(9).enumerated()), id: \.element.key) { index, page in
                Button(page.localizedTitle) { WindowOpener.openMain(page: page.key) }
                    .keyboardShortcut(KeyEquivalent(Character("\(index + 1)")))
            }
        }
        CommandGroup(replacing: .help) {
            Button("Welcome to Activity+") {
                WindowOpener.openMain()
                AppServices.shared.showsWelcome = true
            }
        }
    }
}
