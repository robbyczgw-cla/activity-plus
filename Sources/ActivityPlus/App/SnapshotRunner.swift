import ActivityCore
import AppKit
import SwiftUI

/// Debug aid: `ACTIVITYPLUS_SNAPSHOTS=/some/dir open Activity+.app` renders every page of the main
/// window (and the menu bar panel) to PNG files, then quits. Uses the app's own view hierarchy,
/// so it needs no screen-recording permission. Used to check layouts before committing.
@MainActor
enum SnapshotRunner {
    static let selectNotification = Notification.Name("ActivityPlusSelectPage")
    static var isActive: Bool { ProcessInfo.processInfo.environment["ACTIVITYPLUS_SNAPSHOTS"] != nil }

    static func runIfRequested() {
        guard let dir = ProcessInfo.processInfo.environment["ACTIVITYPLUS_SNAPSHOTS"] else { return }
        // ACTIVITYPLUS_APPEARANCE=dark|light renders marketing shots in one consistent look.
        switch ProcessInfo.processInfo.environment["ACTIVITYPLUS_APPEARANCE"] {
        case "dark": NSApp.appearance = NSAppearance(named: .darkAqua)
        case "light": NSApp.appearance = NSAppearance(named: .aqua)
        default: break
        }
        let pages = (ProcessInfo.processInfo.environment["ACTIVITYPLUS_PAGES"] ?? "overview,metric:cpu,metric:memory,metric:gpu,metric:disk,metric:network,metric:energy,battery,sensors,projects,history,alerts,sound,diagnosis,startup,storage,weekly,automations,sleep,connections")
            .split(separator: ",").map(String.init)
        let warmup = Double(ProcessInfo.processInfo.environment["ACTIVITYPLUS_WARMUP"] ?? "12") ?? 12
        Task { @MainActor in
            // macOS remembers a window that was closed or hidden in the last run; snapshots always need it.
            try? await Task.sleep(for: .seconds(1))
            if !NSApp.windows.contains(where: { $0.identifier?.rawValue.contains("main") == true && $0.isVisible }) { WindowOpener.openMain() }
            // Long-running scans start right away so their results are on screen by snapshot time.
            if pages.contains("storage") { AppServices.shared.scanStorage() }
            if pages.contains("startup") || pages.contains("diagnosis") { AppServices.shared.scanStartupItems() }
            try? await Task.sleep(for: .seconds(warmup))
            // ACTIVITYPLUS_RECORD_SECONDS=n records a real session of n seconds first (use with ACTIVITYPLUS_HISTORY_DB).
            if let seconds = Double(ProcessInfo.processInfo.environment["ACTIVITYPLUS_RECORD_SECONDS"] ?? "") {
                AppServices.shared.startRecording(name: "Snapshot test")
                try? await Task.sleep(for: .seconds(seconds))
                AppServices.shared.stopRecording()
            }
            try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
            for window in NSApp.windows {
                NSLog("snapshot window: title=%@ id=%@ class=%@ visible=%d size=%@", window.title, window.identifier?.rawValue ?? "-",
                      String(describing: type(of: window)), window.isVisible ? 1 : 0, NSStringFromSize(window.frame.size))
            }
            NSLog("snapshot statusItems: %d configured, %d NSStatusBarWindows", MenuBarItemStore.load().count,
                  NSApp.windows.filter { String(describing: type(of: $0)) == "NSStatusBarWindow" }.count)
            // ACTIVITYPLUS_WINDOW_SIZE=1080x1700 renders long pages in full. The dev build shares its
            // defaults with the installed app, so the original frame is put back afterwards.
            var resized: (window: NSWindow, frame: NSRect)?
            if let spec = ProcessInfo.processInfo.environment["ACTIVITYPLUS_WINDOW_SIZE"],
               case let parts = spec.split(separator: "x").compactMap({ Double($0) }), parts.count == 2,
               let window = NSApp.windows.first(where: { $0.title == "Activity+" || $0.identifier?.rawValue.contains("main") == true }) {
                resized = (window, window.frame)
                window.setContentSize(NSSize(width: parts[0], height: parts[1]))
                try? await Task.sleep(for: .seconds(1))
            }
            defer { if let resized { resized.window.setFrame(resized.frame, display: false) } }
            // ACTIVITYPLUS_FILM=1 films a real "Find the Cause" run on the GPU page as numbered PNG frames
            // (15 per second) for the demo video, instead of the page snapshots.
            if ProcessInfo.processInfo.environment["ACTIVITYPLUS_FILM"] != nil {
                if ProcessInfo.processInfo.environment["ACTIVITYPLUS_FILM"] == "tour" { await filmTour(to: dir) } else { await film(to: dir) }
                NSApp.terminate(nil)
                return
            }
            for page in pages {
                NotificationCenter.default.post(name: selectNotification, object: page)
                try? await Task.sleep(for: .seconds(Double(ProcessInfo.processInfo.environment["ACTIVITYPLUS_PAGE_WAIT"] ?? "2") ?? 2))
                if let window = NSApp.windows.first(where: { $0.title == "Activity+" || $0.identifier?.rawValue.contains("main") == true }),
                   let view = window.contentView {
                    save(view, to: "\(dir)/\(page.replacingOccurrences(of: ":", with: "-")).png")
                }
            }
            if ProcessInfo.processInfo.environment["ACTIVITYPLUS_TEST_SEARCH"] != nil { await testSearch(to: dir) }
            let previousTab = UserDefaults.standard.string(forKey: "menuBarPanelTab")
            for tab in MenuBarPanel.Tab.allCases {
                UserDefaults.standard.set(tab.rawValue, forKey: "menuBarPanelTab")
                snapshotPanel(to: "\(dir)/menubar-\(tab.rawValue).png")
            }
            UserDefaults.standard.set(previousTab ?? MenuBarPanel.Tab.overview.rawValue, forKey: "menuBarPanelTab")
            for dark in [false, true] { snapshotWidgetGallery(dark: dark, to: "\(dir)/widgets-\(dark ? "dark" : "light").png") }
            let previousSettingsTab = UserDefaults.standard.string(forKey: "settingsTab")
            for tab in ["general", "menuBar", "panel", "window", "units", "performance", "sharing", "updates"] {
                UserDefaults.standard.set(tab, forKey: "settingsTab")
                snapshotHosted(SettingsView(), size: NSSize(width: 640, height: 620), to: "\(dir)/settings-\(tab).png")
            }
            UserDefaults.standard.set(previousSettingsTab ?? "general", forKey: "settingsTab")
            for step in 0..<3 {
                snapshotHosted(WelcomeView(step: step) {}.background(.windowBackground), size: NSSize(width: 560, height: 470), to: "\(dir)/welcome-\(step + 1).png")
            }
            snapshotHosted(QuickSearchView {}.padding(30).background(.windowBackground), size: NSSize(width: 600, height: 480), to: "\(dir)/quicksearch.png")
            for dark in [false, true] {
                if let png = ShareCard.pngData(Monitor.shared.snapshot, dark: dark) {
                    try? png.write(to: URL(fileURLWithPath: "\(dir)/sharecard-\(dark ? "dark" : "light").png"))
                }
            }
            NotchController.renderSnapshots(to: dir)
            OtherMacsView.renderSnapshots(to: dir)
            WidgetSnapshots.render(to: dir)
            NSApp.terminate(nil)
        }
    }

    /// ACTIVITYPLUS_TEST_SEARCH=storage drives ⌘K with real key events sent to the window: type, arrow down, Return.
    private static func testSearch(to dir: String) async {
        guard let window = NSApp.windows.first(where: { $0.title == "Activity+" || $0.identifier?.rawValue.contains("main") == true }),
              let view = window.contentView else { return }
        func press(_ characters: String, code: UInt16) async {
            for type in [NSEvent.EventType.keyDown, .keyUp] {
                if let event = NSEvent.keyEvent(with: type, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                windowNumber: window.windowNumber, context: nil, characters: characters,
                                                charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code) { window.sendEvent(event) }
            }
            try? await Task.sleep(for: .milliseconds(150))
        }
        AppServices.shared.showsQuickSearch = true
        try? await Task.sleep(for: .seconds(1))
        for character in ProcessInfo.processInfo.environment["ACTIVITYPLUS_TEST_SEARCH"] ?? "" { await press(String(character), code: 0) }
        save(view, to: "\(dir)/search-1-typed.png")
        await press("\u{F701}", code: 125)
        save(view, to: "\(dir)/search-2-down.png")
        await press("\u{F700}", code: 126)
        await press("\r", code: 36)
        try? await Task.sleep(for: .seconds(1))
        NSLog("search test: closed=%d page=%@", AppServices.shared.showsQuickSearch ? 0 : 1, window.title)
        save(view, to: "\(dir)/search-3-return.png")
    }

    /// ACTIVITYPLUS_FILM=tour: frames of the Overview crosshair, a ⌘K search and the main pages, for the release film.
    private static func filmTour(to dir: String) async {
        guard let window = NSApp.windows.first(where: { $0.title == "Activity+" || $0.identifier?.rawValue.contains("main") == true }),
              let view = window.contentView else { return }
        func shoot(_ name: String, after seconds: Double = 0.05) async {
            try? await Task.sleep(for: .seconds(seconds))
            save(view, to: "\(dir)/\(name).png")
        }
        func show(_ page: String) { NotificationCenter.default.post(name: selectNotification, object: page) }
        for page in ["metric:cpu", "metric:memory", "metric:network", "metric:disk", "sensors", "history", "sessions", "weekly", "battery", "diagnosis"] {
            show(page)
            await shoot("page-" + page.replacingOccurrences(of: ":", with: "-"), after: 3)
        }
        show("overview")
        await shoot("overview", after: 2.5)
        DemoDriver.shared.frozen = true
        for frame in 0..<120 {
            let t = Double(frame) / 119
            DemoDriver.shared.pointer = 0.97 - 0.75 * (t * t * (3 - 2 * t))
            await shoot(String(format: "sweep-%03d", frame))
        }
        DemoDriver.shared.pointer = nil
        AppServices.shared.showsQuickSearch = true
        await shoot("search-0", after: 1)
        for (index, character) in "storage".enumerated() {
            for type in [NSEvent.EventType.keyDown, .keyUp] {
                NSEvent.keyEvent(with: type, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                                 context: nil, characters: String(character), charactersIgnoringModifiers: String(character), isARepeat: false, keyCode: 0)
                    .map(window.sendEvent)
            }
            await shoot("search-\(index + 1)", after: 0.25)
        }
        AppServices.shared.showsQuickSearch = false
        DemoDriver.shared.frozen = false
        show("storage")
        await shoot("page-storage", after: 4)
    }

    private static func film(to dir: String) async {
        NotificationCenter.default.post(name: selectNotification, object: "metric:gpu")
        // Like a real click on the button: Activity+ is the active app during the run.
        NSApp.activate()
        try? await Task.sleep(for: .seconds(2))
        guard let window = NSApp.windows.first(where: { $0.title == "Activity+" || $0.identifier?.rawValue.contains("main") == true }),
              let view = window.contentView else { return }
        let interval = 1.0 / 15
        var frame = 0
        func shoot() {
            save(view, to: String(format: "%@/frame-%05d.png", dir, frame))
            frame += 1
        }
        // A few seconds of the busy GPU before the run, then the run, then the result.
        let lead = Double(ProcessInfo.processInfo.environment["ACTIVITYPLUS_FILM_LEAD"] ?? "4") ?? 4
        let start = Date()
        while Date().timeIntervalSince(start) < lead { shoot(); try? await Task.sleep(for: .seconds(interval)) }
        NSLog("film: run starts at frame %d", frame)
        GPUCauseFinder.shared.start()
        try? await Task.sleep(for: .seconds(0.2))
        while GPUCauseFinder.shared.isRunning { shoot(); try? await Task.sleep(for: .seconds(interval)) }
        NSLog("film: result at frame %d", frame)
        let end = Date()
        while Date().timeIntervalSince(end) < 5 { shoot(); try? await Task.sleep(for: .seconds(interval)) }
    }

    /// Every module in every style it supports, as the menu bar would draw it.
    private static func snapshotWidgetGallery(dark: Bool, to path: String) {
        let ink: Color = dark ? .white : .black
        let gallery = VStack(alignment: .leading, spacing: 6) {
            ForEach(MenuBarItemConfig.Module.allCases) { module in
                HStack(spacing: 14) {
                    Text(module.title).font(.caption).frame(width: 90, alignment: .leading).foregroundStyle(ink)
                    ForEach(module.styles) { style in
                        let config: MenuBarItemConfig = {
                            var c = MenuBarItemConfig(module: module, style: style)
                            c.showLabel = style != .text
                            c.colorMode = [.ring, .gauge, .dot, .battery, .coreBars].contains(style) ? .byLevel : .monochrome
                            return c
                        }()
                        MenuBarWidget(config: config, reading: ModuleReading.read(config, monitor: Monitor.shared, services: AppServices.shared), ink: ink)
                    }
                }
            }
            // The three battery states side by side, whatever this Mac is doing right now.
            HStack(spacing: 14) {
                Text("Battery states").font(.caption).frame(width: 90, alignment: .leading).foregroundStyle(ink)
                ForEach([(ModuleReading.Power.charging, 0.45), (.pluggedIn, 0.8), (.none, 0.15)], id: \.1) { power, level in
                    ForEach([MenuBarItemConfig.Style.battery, .text], id: \.self) { style in
                        let config: MenuBarItemConfig = {
                            var c = MenuBarItemConfig(module: .battery, style: style)
                            c.showLabel = true
                            c.colorMode = style == .battery ? .byLevel : .monochrome
                            return c
                        }()
                        let reading: ModuleReading = {
                            var r = ModuleReading()
                            r.text = Format.percent(level * 100); r.level = level; r.power = power
                            return r
                        }()
                        MenuBarWidget(config: config, reading: reading, ink: ink)
                    }
                }
            }
        }
        .padding(12)
        .background(dark ? Color(white: 0.15) : Color(white: 0.93))
        snapshotHosted(gallery, size: nil, to: path)
    }

    static func snapshotHosted<V: View>(_ view: V, size: NSSize?, to path: String) {
        let host = NSHostingView(rootView: view.environment(Monitor.shared).environment(AppServices.shared))
        host.frame = NSRect(origin: .zero, size: size ?? host.fittingSize)
        let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        save(host, to: path)
    }

    private static func snapshotPanel(to path: String) {
        let host = NSHostingView(rootView: MenuBarPanel()
            .environment(Monitor.shared)
            .environment(AppServices.shared)
            .background(.windowBackground))
        host.frame = NSRect(origin: .zero, size: host.fittingSize)
        let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        save(host, to: path)
    }

    /// Always renders at 2× so screenshots stay sharp even when the Mac drives a 1× display.
    private static func save(_ view: NSView, to path: String) {
        let size = view.bounds.size
        guard size.width > 0, size.height > 0,
              let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * 2), pixelsHigh: Int(size.height * 2),
                                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)
        else { return }
        rep.size = size
        view.cacheDisplay(in: view.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
    }
}
