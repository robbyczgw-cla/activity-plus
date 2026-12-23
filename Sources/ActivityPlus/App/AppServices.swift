import ActivityCore
import AppKit
import Foundation
import Observation
import UserNotifications

/// Everything that consumes the live stream besides the views: history, alerts, dev servers, volume.
@MainActor @Observable
final class AppServices {
    static let shared = AppServices()

    /// ACTIVITYPLUS_HISTORY_DB points tests and snapshots at a throwaway database.
    let history = HistoryStore(url: ProcessInfo.processInfo.environment["ACTIVITYPLUS_HISTORY_DB"].map { URL(fileURLWithPath: $0) })
    private(set) var alerts: [AppAlert] = []
    private(set) var projects = ProjectScanner.Result()
    private(set) var projectsScannedAt: Date?

    var alertSettings: AlertSettings {
        didSet {
            engine.settings = alertSettings
            if let data = try? JSONEncoder().encode(alertSettings) { UserDefaults.standard.set(data, forKey: "alertSettings") }
        }
    }

    /// Latest ping per target (router first), when connection quality is on.
    private(set) var pings: [PingResult] = []
    @ObservationIgnored private var pinging = false
    @ObservationIgnored private var pingTimer: Timer?

    /// The recording session that is running, if any.
    private(set) var recording: RecordingSession?
    /// Bumped whenever sessions are added, stopped, renamed or deleted, so lists reload.
    private(set) var sessionsRevision = 0
    /// Bumped when a new daily battery ledger row is written.
    private(set) var batteryLedgerRevision = 0
    @ObservationIgnored private var lastBatteryLedgerKey: (day: String, cycles: Int, maxMAh: Int)?

    @ObservationIgnored private let engine: AlertEngine
    @ObservationIgnored private let scanner = ProjectScanner()
    @ObservationIgnored private let scanQueue = DispatchQueue(label: "at.hifiteam.activityplus.projects", qos: .utility)
    @ObservationIgnored private var scanning = false
    @ObservationIgnored private var lastScan = Date.distantPast
    @ObservationIgnored private var lastPrune = Date.distantPast
    @ObservationIgnored private lazy var volume = AppVolumeController()
    /// Apps that stopped responding (beachball), from WindowServer's own flag.
    @ObservationIgnored let hangs = HangDetector()

    private init() {
        let stored = UserDefaults.standard.data(forKey: "alertSettings").flatMap { try? JSONDecoder().decode(AlertSettings.self, from: $0) }
        let settings = stored ?? AlertSettings()
        alertSettings = settings
        engine = AlertEngine(settings: settings)
        alerts = Self.loadAlertLog()
        loadAutomations()
    }

    var volumeController: AppVolumeController { volume }

    private func recordFreeze(_ hang: HangDetector.Hang, report: FreezeSample.Report?) {
        var detail = String(localized: "It froze for \(Format.elapsed(hang.duration)) at \(hang.started.formatted(date: .omitted, time: .shortened)).")
        if let report, let stuck = report.mainThreadPath.last {
            if let own = report.ownFrame, own != stuck {
                detail += " " + String(localized: "It was stuck in \(own), waiting in \(stuck).")
            } else {
                detail += " " + String(localized: "It was waiting in \(stuck).")
            }
        }
        var alert = AppAlert(date: Date(), kind: .hang, appID: nil, appName: hang.name,
                             title: String(localized: "\(hang.name) stopped responding"), detail: detail)
        alert.reportPath = report?.url.path
        record(alert)
    }

    /// Call stacks being taken for freezes in progress, by hang id.
    @ObservationIgnored private var freezeSamples: [UUID: Task<FreezeSample.Report?, Never>] = [:]
    /// Last sample per app, so a frequently freezing app is not sampled over and over.
    @ObservationIgnored private var lastFreezeSample: [String: Date] = [:]

    /// Three seconds of call stacks while the app is still stuck, at most once per app every 10 minutes.
    private func sampleFreeze(_ hang: HangDetector.Hang) {
        let key = hang.bundleID ?? hang.name
        if let last = lastFreezeSample[key], Date().timeIntervalSince(last) < 600 { return }
        lastFreezeSample[key] = Date()
        freezeSamples[hang.id] = Task { await FreezeSample.capture(pid: hang.pid, name: hang.name) }
    }

    func attach(to monitor: Monitor) {
        hangs.onHangStarted = { [weak self] hang in self?.sampleFreeze(hang) }
        hangs.onHangEnded = { [weak self] hang in
            // Short stutters happen all the time; only report real freezes.
            guard let self else { return }
            let sampling = freezeSamples.removeValue(forKey: hang.id)
            guard hang.duration >= 5 else { return }
            Task { @MainActor [weak self] in
                // A short freeze can end while its stacks are still being taken: wait for them.
                let report = await sampling?.value
                self?.recordFreeze(hang, report: report)
            }
        }
        history.prune()
        history.closeDanglingSessions()
        startConnectionQuality()
        lastPrune = Date()
        monitor.observers.append { [weak self] snapshot in
            MainActor.assumeIsolated { self?.handle(snapshot) }
        }
        NotificationHandler.shared.install()
        WidgetPublisher.shared.attach(to: monitor)
        // WindowServer's "not responding" flag on its own 3-second clock: tied to sampling it ran only
        // every 10 s with the window closed, and a freeze needs two polls in a row, so only freezes
        // longer than 20 s were caught. One flag check per open app is cheap.
        hangTimer = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { if Performance.hangs { self?.hangs.poll() } }
        }
        testFreezeIfRequested()
        BackupWatcher.shared.start(services: self)
        CheckUpService.shared.start()
        BackgroundDiagnosis.shared.start(services: self)
        // VPNs: a local list, cheap to read; a drop is reported once it lasts a minute.
        vpnTimer = Timer.scheduledTimer(withTimeInterval: 20, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkVPN() }
        }
    }

    @ObservationIgnored private var vpnTimer: Timer?
    @ObservationIgnored private var vpnWatch = VPNWatch()

    private func checkVPN() {
        guard alertSettings.enabled, alertSettings.systemAlerts else { return }
        Task.detached(priority: .utility) {
            let services = VPNWatch.read()
            await MainActor.run {
                for vpn in self.vpnWatch.update(services) {
                    self.record(AppAlert(date: Date(), kind: .vpn, appID: nil, appName: vpn.name,
                                         title: String(localized: "VPN \"\(vpn.name)\" disconnected"),
                                         detail: String(localized: "It has been off for over a minute. Traffic now goes out without the VPN.")))
                }
            }
        }
    }

    /// Debug aid: ACTIVITYPLUS_TEST_FREEZE=<bundle id> reports that app as frozen for 8 seconds right after
    /// launch, so sampling and the alert can be tested without a real beachball (WindowServer sets its
    /// "not responding" flag only after real user input).
    private func testFreezeIfRequested() {
        guard let bundleID = ProcessInfo.processInfo.environment["ACTIVITYPLUS_TEST_FREEZE"],
              let app = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first else { return }
        let started = Date()
        let hang = HangDetector.Hang(id: UUID(), pid: app.processIdentifier, bundleID: bundleID,
                                     name: app.localizedName ?? bundleID, started: started, ended: nil)
        hangs.onHangStarted?(hang)
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(8))
            var ended = hang
            ended.ended = Date()
            self?.hangs.onHangEnded?(ended)
        }
    }

    private func handle(_ snapshot: SystemSnapshot) {
        history.record(snapshot)
        if let battery = snapshot.battery { recordBatteryLedgerIfNeeded(battery, at: snapshot.date) }
        if let recording { history.recordSession(recording.id, snapshot: snapshot) }
        // Keep the promise of 30 days also when Activity+ runs for weeks without a restart.
        if snapshot.date.timeIntervalSince(lastPrune) >= 86_400 {
            lastPrune = snapshot.date
            history.prune()
        }
        // The scanner's state is only touched on its own queue (scan() runs there too).
        let scanner = scanner
        let processes = snapshot.apps.flatMap(\.processes)
        let date = snapshot.date
        scanQueue.async { scanner.observe(processes, at: date) }

        engine.evaluate(snapshot).forEach(record)

        // lsof for dev servers: every 5 s while you look, every 60 s otherwise.
        let scanEvery: TimeInterval = Monitor.shared.isVisible ? 5 : 60
        if Performance.devServers, Date().timeIntervalSince(lastScan) >= scanEvery { scanProjects(snapshot) }
        runAutomations(snapshot)
        if Date().timeIntervalSince(lastSlowRefresh) >= 60 {
            refreshSlowData()
            if Performance.insights { refreshInsights() } else { anomalies = []; leaks = [:] }
            notifyWeeklyReportIfDue()
            CheckUpService.shared.tick()
        }
    }

    private func recordBatteryLedgerIfNeeded(_ battery: BatteryStats, at date: Date) {
        guard let full = battery.fullChargeCapacity, let design = battery.designCapacity, full > 0, design > 0 else { return }
        let key = (day: BatteryLedger.dayKey(for: date), cycles: battery.cycleCount, maxMAh: full)
        if let last = lastBatteryLedgerKey, last == key { return }
        lastBatteryLedgerKey = key
        let store = history
        Task.detached(priority: .utility) {
            store.recordBatteryLedger(battery, at: date)
            await MainActor.run { self.batteryLedgerRevision += 1 }
        }
    }

    func scanProjects(_ snapshot: SystemSnapshot? = nil) {
        guard !scanning else { return }
        scanning = true
        lastScan = Date()
        let processes = (snapshot ?? Monitor.shared.snapshot).apps.flatMap(\.processes)
        let scanner = scanner
        scanQueue.async {
            let result = scanner.scan(processes)
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self.projects = result
                    self.projectsScannedAt = Date()
                    self.scanning = false
                }
            }
        }
    }

    // MARK: Accessories, totals, navigation

    private(set) var accessories: [DeviceBattery] = []
    private(set) var today = HistoryStore.Totals()
    private(set) var week = HistoryStore.Totals()
    /// A page the main window should show next (set by the menu bar panel).
    var requestedPage: String?
    var showsQuickSearch = false
    var showsWelcome = WelcomeView.isPending
    /// Search text for the next metric page that opens (set by ⌘K).
    var requestedSearch: String?
    @ObservationIgnored private var lastSlowRefresh = Date.distantPast
    @ObservationIgnored private var hangTimer: Timer?
    @ObservationIgnored private var lowBatteryWarned: [String: Date] = [:]

    /// Work that only needs doing about once a minute.
    private func refreshSlowData() {
        lastSlowRefresh = Date()
        let store = history
        let startOfDay = Calendar.current.startOfDay(for: Date())
        Task.detached(priority: .utility) {
            let devices = DeviceBatterySampler.sample()
            let today = store.totals(since: startOfDay)
            let week = store.totals(since: Date().addingTimeInterval(-7 * 86_400))
            await MainActor.run {
                self.accessories = devices
                self.today = today
                self.week = week
                self.warnAboutLowAccessories(devices)
            }
        }
    }

    private func warnAboutLowAccessories(_ devices: [DeviceBattery]) {
        guard alertSettings.enabled, alertSettings.systemAlerts else { return }
        for device in devices where device.lowest <= 15 {
            if let last = lowBatteryWarned[device.name], Date().timeIntervalSince(last) < 6 * 3600 { continue }
            lowBatteryWarned[device.name] = Date()
            record(AppAlert(date: Date(), kind: .accessory, appID: nil, appName: device.name,
                            title: String(localized: "\(device.name) is almost empty"), detail: String(localized: "\(device.lowest) % battery left.")))
        }
    }

    // MARK: Insights: unusual activity, leaks, weekly report

    private(set) var anomalies: [Anomaly] = []
    private(set) var leaks: [String: LeakForecast] = [:]
    @ObservationIgnored private var baselines: [String: HistoryStore.Baseline] = [:]
    @ObservationIgnored private var baselinesLoadedAt = Date.distantPast
    /// When each insight last notified; persisted so restarts do not repeat the same warning.
    @ObservationIgnored private var insightNotified: [String: Date] = {
        let stored = UserDefaults.standard.dictionary(forKey: "insightNotified") as? [String: Double] ?? [:]
        return stored.mapValues { Date(timeIntervalSince1970: $0) }
    }() {
        didSet {
            let recent = insightNotified.filter { Date().timeIntervalSince($0.value) < 86_400 }
            UserDefaults.standard.set(recent.mapValues(\.timeIntervalSince1970), forKey: "insightNotified")
        }
    }

    private func refreshInsights() {
        let store = history
        if Date().timeIntervalSince(baselinesLoadedAt) > 1800 {
            baselinesLoadedAt = Date()
            // Normal = the last 7 days up to the start of today, so today's odd behavior does not become normal.
            let today = Calendar.current.startOfDay(for: Date())
            Task.detached(priority: .utility) {
                let loaded = store.baselines(from: today.addingTimeInterval(-7 * 86_400), to: today)
                await MainActor.run { self.baselines = loaded }
            }
        }
        let monitor = Monitor.shared
        var found = AnomalyDetector.detect(apps: monitor.snapshot.apps, baselines: baselines,
                                           recentCPU: monitor.history.appCPU.mapValues(\.values))

        // Leak forecast for the five biggest apps: 2 h of 5-minute averages plus the live value.
        let candidates = monitor.snapshot.apps.filter { $0.kind != .system }.sorted { $0.memory > $1.memory }.prefix(5)
        let since = Date().addingTimeInterval(-2 * 3600)
        var forecasts: [String: LeakForecast] = [:]
        for app in candidates {
            let series = store.appSeries(app.id, since: since)
            // An app that gained processes (new tabs, new sessions) grows for a reason; only a stable set can leak.
            let counts = series.map(\.processes) + [app.processes.count]
            guard counts.allSatisfy({ $0 != nil }), let low = counts.compactMap({ $0 }).min(),
                  let high = counts.compactMap({ $0 }).max(), high - low <= 1 else { continue }
            var points = series.map { (date: $0.date, memory: $0.memory) }
            points.append((Date(), Double(app.memory)))
            if let forecast = LeakDetector.forecast(points) {
                forecasts[app.id] = forecast
                let perHour = Format.memory(UInt64(forecast.growthPerHour))
                let inTwoHours = Format.memory(UInt64(forecast.projected(hours: 2)))
                found.append(Anomaly(appID: app.id, appName: app.name, kind: .leak,
                                     title: String(localized: "\(app.name) looks like it is leaking memory"),
                                     detail: String(localized: "It grows by about \(perHour) per hour and will be at \(inTwoHours) in 2 hours. Restarting it frees the memory."),
                                     factor: forecast.growthPerHour / 1e8))
            }
        }
        leaks = forecasts
        anomalies = found

        guard alertSettings.enabled else { return }
        for anomaly in found where !alertSettings.ignoredApps.contains(anomaly.appID) {
            // A leak gets worse and is worth repeating; "busier than usual" is news once a day.
            let pause: TimeInterval = anomaly.kind == .leak ? 3 * 3600 : 24 * 3600
            if let last = insightNotified[anomaly.id], Date().timeIntervalSince(last) < pause { continue }
            insightNotified[anomaly.id] = Date()
            record(AppAlert(date: Date(), kind: anomaly.kind == .leak ? .leak : .unusual, appID: anomaly.appID,
                            appName: anomaly.appName, title: anomaly.title, detail: anomaly.detail))
        }
    }

    func weeklyReport(current: Bool = false) async -> WeeklyReport {
        let store = history
        let bounds = WeeklyReport.weekBounds(current: current)
        return await Task.detached(priority: .utility) {
            WeeklyReport.build(from: store, start: bounds.start, end: bounds.end)
        }.value
    }

    /// Monday from 9:00: one notification with last week's summary.
    private func notifyWeeklyReportIfDue() {
        let now = Date()
        var calendar = Calendar(identifier: .iso8601)
        calendar.timeZone = .current
        guard calendar.component(.weekday, from: now) == 2, calendar.component(.hour, from: now) >= 9,
              UserDefaults.standard.object(forKey: "weeklyReportEnabled") as? Bool ?? true else { return }
        let week = calendar.component(.weekOfYear, from: now)
        guard UserDefaults.standard.integer(forKey: "weeklyReportNotifiedWeek") != week else { return }
        UserDefaults.standard.set(week, forKey: "weeklyReportNotifiedWeek")
        Task {
            let report = await weeklyReport()
            guard !report.topEnergy.isEmpty else { return }
            record(AppAlert(date: Date(), kind: .weekly, appID: nil, appName: String(localized: "Weekly Report"),
                            title: String(localized: "Your Mac last week"), detail: report.headline))
        }
    }

    /// Adds an alert to the log and shows it as a notification.
    func record(_ alert: AppAlert) {
        alerts.insert(alert, at: 0)
        if alerts.count > 200 { alerts.removeLast(alerts.count - 200) }
        saveAlertLog()
        notify(alert)
    }

    // MARK: Automations

    var automationRules: [AutomationRule] = [] {
        didSet {
            if let data = try? JSONEncoder().encode(automationRules) { UserDefaults.standard.set(data, forKey: "automationRules") }
        }
    }
    /// Matches waiting for the user's OK (also offered as notification buttons).
    private(set) var pendingAutomations: [AutomationMatch] = []
    private(set) var automationLog: [(date: Date, text: String)] = []
    @ObservationIgnored private let automationEngine = AutomationEngine()

    private func loadAutomations() {
        if let data = UserDefaults.standard.data(forKey: "automationRules"),
           let rules = try? JSONDecoder().decode([AutomationRule].self, from: data) {
            automationRules = rules
        }
    }

    private func runAutomations(_ snapshot: SystemSnapshot) {
        guard !automationRules.isEmpty else { return }
        let servers = projects.projects.flatMap(\.servers)
        for match in automationEngine.evaluate(automationRules, snapshot: snapshot, servers: servers) {
            if match.rule.mode == .automatic || match.rule.action == .notify {
                perform(match)
            } else {
                pendingAutomations.removeAll { $0.id == match.id }
                pendingAutomations.insert(match, at: 0)
                NotificationHandler.shared.askAboutAutomation(match)
            }
        }
    }

    func approve(_ matchID: String) {
        guard let match = pendingAutomations.first(where: { $0.id == matchID }) else { return }
        pendingAutomations.removeAll { $0.id == matchID }
        perform(match)
    }

    func dismiss(_ matchID: String) {
        pendingAutomations.removeAll { $0.id == matchID }
    }

    private func perform(_ match: AutomationMatch) {
        var done: String
        switch (match.rule.action, match.target) {
        case (.notify, _):
            done = match.reason
        case (.quitTriggeringApp, .app(let app)):
            ProcessActions.quit(app, force: false)
            done = "Asked \(app.name) to quit. \(match.reason)"
        case (.quitApp(let appID, let name), _):
            if let app = Monitor.shared.snapshot.apps.first(where: { $0.id == appID }) {
                ProcessActions.quit(app, force: false)
                done = "Asked \(name) to quit. \(match.reason)"
            } else {
                done = "\(name) was not running. \(match.reason)"
            }
        case (.stopDevServer, .server(let server)):
            ProjectScanner.stop(server)
            done = "Stopped \(server.command) and freed \(Format.memory(server.memory)). \(match.reason)"
            scanProjects()
        default:
            done = match.reason
        }
        automationLog.insert((Date(), done), at: 0)
        if automationLog.count > 100 { automationLog.removeLast() }
        record(AppAlert(date: Date(), kind: .automation, appID: nil, appName: "Automation",
                        title: match.rule.action == .notify ? match.rule.summary : "Automation ran", detail: done))
    }

    // MARK: Startup items & storage (extras)

    private(set) var startupItems: [StartupItem] = []
    private(set) var startupScannedAt: Date?
    /// Size map of the home folder for Storage → Explore and Biggest.
    let diskIndex = DiskIndexModel()
    private(set) var storage: [AppDiskUsage] = []
    private(set) var storageProgress: (fraction: Double, item: String)?
    private(set) var storageScannedAt: Date?
    @ObservationIgnored private var storageScanner: StorageScanner?

    func scanStartupItems() {
        Task.detached(priority: .utility) {
            let items = StartupItemsScanner.scan()
            await MainActor.run {
                self.startupItems = items
                self.startupScannedAt = Date()
            }
        }
    }

    func scanStorage() {
        guard storageProgress == nil else { return }
        let scanner = StorageScanner()
        storageScanner = scanner
        storageProgress = (0, "")
        Task.detached(priority: .utility) {
            let result = scanner.scan { fraction, item in
                Task { @MainActor in
                    if AppServices.shared.storageProgress != nil { AppServices.shared.storageProgress = (fraction, item) }
                }
            }
            await MainActor.run {
                self.storage = Self.deduplicated(result)
                self.storageProgress = nil
                self.storageScannedAt = Date()
            }
        }
    }

    /// Two copies of an app (e.g. two Godot versions) share one set of Library folders.
    /// Count each folder once, for the first (largest) app, and tell same-named apps apart by folder.
    static func deduplicated(_ apps: [AppDiskUsage]) -> [AppDiskUsage] {
        var seen: Set<String> = []
        let names = Dictionary(grouping: apps, by: \.name).filter { $0.value.count > 1 }.keys
        return apps.compactMap { app in
            var copy = app
            copy.locations = app.locations.filter { $0.kind == .bundle || seen.insert($0.path).inserted }
            guard !copy.locations.isEmpty else { return nil }
            if names.contains(app.name), let bundle = app.bundlePath {
                let folder = (bundle as NSString).deletingLastPathComponent.replacingOccurrences(of: NSHomeDirectory(), with: "~")
                let file = ((bundle as NSString).lastPathComponent as NSString).deletingPathExtension
                copy = AppDiskUsage(id: app.id, name: file == app.name ? "\(app.name) (\(folder))" : file,
                                    bundlePath: app.bundlePath, bundleID: app.bundleID, lastUsed: app.lastUsed, locations: copy.locations)
            }
            return copy
        }
        .sorted { $0.totalBytes > $1.totalBytes }
    }

    func cancelStorageScan() {
        storageScanner?.cancel()
    }

    /// Removes trashed locations from the cached results so the list updates without a rescan.
    func didTrash(_ paths: Set<String>) {
        storage = storage.map { app in
            var copy = app
            copy.locations.removeAll { paths.contains($0.path) }
            return copy
        }.filter { !$0.locations.isEmpty }
    }

    func clearAlerts() {
        alerts = []
        saveAlertLog()
    }

    func ignore(appID: String) {
        alertSettings.ignoredApps.insert(appID)
    }

    // MARK: Notifications

    private func notify(_ alert: AppAlert) {
        let content = UNMutableNotificationContent()
        content.title = alert.title
        content.body = alert.detail
        content.sound = .default
        content.threadIdentifier = alert.kind.rawValue
        let request = UNNotificationRequest(identifier: alert.id.uuidString, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }

    private static var logURL: URL {
        supportFolder.appendingPathComponent("alerts.json")
    }

    private static var supportFolder: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Activity+", isDirectory: true)
    }

    private static func loadAlertLog() -> [AppAlert] {
        guard let data = try? Data(contentsOf: logURL) else { return [] }
        return (try? JSONDecoder().decode([AppAlert].self, from: data)) ?? []
    }

    private func saveAlertLog() {
        if let data = try? JSONEncoder().encode(alerts) { try? data.write(to: Self.logURL, options: .atomic) }
    }

    // MARK: Recording sessions

    func startRecording(name: String) {
        guard recording == nil else { return }
        let title = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let date = Date()
        let finalName = title.isEmpty ? "Session \(date.formatted(date: .abbreviated, time: .shortened))" : title
        let id = history.startSession(name: finalName, at: date)
        guard id > 0 else { return }
        recording = RecordingSession(id: id, name: finalName, started: date)
        Monitor.shared.recordingActive = true
        sessionsRevision += 1
    }

    func stopRecording() {
        guard let recording else { return }
        history.stopSession(recording.id)
        self.recording = nil
        Monitor.shared.recordingActive = false
        sessionsRevision += 1
    }

    func renameSession(_ id: Int64, to name: String) {
        history.renameSession(id, to: name)
        sessionsRevision += 1
    }

    func deleteSession(_ id: Int64) {
        history.deleteSession(id)
        sessionsRevision += 1
    }

    // MARK: Connection quality

    private func startConnectionQuality() {
        pingTimer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.probeConnection() }
        }
        probeConnection()
    }

    /// Runs one round now (also when the switch was just turned on).
    func probeConnection() {
        guard Performance.connectionQuality, !pinging else { return }
        pinging = true
        let target = Performance.pingTarget
        let history = history
        DispatchQueue.global(qos: .utility).async {
            var results: [PingResult] = []
            if let gateway = NetworkInfo.primaryGateway(), let r = ConnectionProbe.ping(gateway) { results.append(r) }
            if !target.isEmpty, let r = ConnectionProbe.ping(target) { results.append(r) }
            results.forEach(history.record)
            DispatchQueue.main.async { [weak self] in
                self?.pings = results
                self?.pinging = false
            }
        }
    }
}
