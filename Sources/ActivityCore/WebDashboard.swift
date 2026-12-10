import CryptoKit
import Foundation
import Network
import SQLite3
import SystemConfiguration

/// Shared configuration and helpers for the optional read-only local web dashboard (`aplus serve`).
public enum WebDashboard {
    public static let schema = 1
    public static let defaultHost = "127.0.0.1"
    public static let defaultPort: UInt16 = 8765
    public static let defaultInterval: TimeInterval = 2

    public static var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.6.0"
    }

    /// True for loopback bind addresses (`127.0.0.1`, `127.x.y.z`, `localhost`, `::1`).
    public static func isLoopbackHost(_ host: String) -> Bool {
        let trimmed = host.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if trimmed == "localhost" || trimmed == "::1" { return true }
        if let ipv4 = IPv4Address(trimmed), ipv4.rawValue.first == 127 { return true }
        if let ipv6 = IPv6Address(trimmed), ipv6 == .loopback { return true }
        return false
    }

    static func encodeJSON<T: Encodable>(_ value: T) throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(value)
    }

    static func decodeJSON<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(type, from: data)
    }

    static func finite(_ value: Double, decimals: Int? = nil) -> Double {
        guard value.isFinite else { return 0 }
        guard let decimals else { return value }
        let factor = pow(10.0, Double(decimals))
        return (value * factor).rounded() / factor
    }

    static func finiteOptional(_ value: Double?, decimals: Int? = nil) -> Double? {
        guard let value, value.isFinite else { return nil }
        return finite(value, decimals: decimals)
    }
}

// MARK: - Host info

public struct WebDashboardHostInfo: Codable, Sendable, Equatable {
    public var name: String
    public var model: String
    public var chip: String
    public var osVersion: String

    public init(name: String, model: String, chip: String, osVersion: String) {
        self.name = name
        self.model = model
        self.chip = chip
        self.osVersion = osVersion
    }

    public static func current() -> WebDashboardHostInfo {
        let name = (SCDynamicStoreCopyComputerName(nil, nil) as String?) ?? Host.current().localizedName ?? "Mac"
        let rawModel = Sys.sysctlString("hw.model") ?? ""
        let modelNames = [
            ("MacBookPro", "MacBook Pro"), ("MacBookAir", "MacBook Air"),
            ("Macmini", "Mac mini"), ("iMac", "iMac"),
            ("MacStudio", "Mac Studio"), ("MacPro", "Mac Pro"),
        ]
        let model = modelNames.first { rawModel.hasPrefix($0.0) }?.1 ?? "Mac"
        return WebDashboardHostInfo(
            name: name,
            model: model,
            chip: Sys.chipName,
            osVersion: ProcessInfo.processInfo.operatingSystemVersionString
        )
    }
}

// MARK: - Health payload

public struct WebDashboardHealth: Codable, Sendable, Equatable {
    public var status: String
    public var version: String

    public init(status: String = "ok", version: String = WebDashboard.version) {
        self.status = status
        self.version = version
    }
}

// MARK: - Live snapshot payload

public struct WebDashboardSnapshot: Codable, Sendable, Equatable {
    public struct CPUCluster: Codable, Sendable, Equatable {
        public var name: String
        public var kind: String
        public var count: Int
        public var usage: Double
        public var clockMHz: Double?

        public init(name: String, kind: String, count: Int, usage: Double, clockMHz: Double? = nil) {
            self.name = name
            self.kind = kind
            self.count = count
            self.usage = usage
            self.clockMHz = clockMHz
        }
    }

    public struct CPU: Codable, Sendable, Equatable {
        public var total: Double
        public var user: Double
        public var system: Double
        public var idle: Double
        public var cores: Int
        public var perCore: [Double]
        public var clusters: [CPUCluster]
        public var loadAverage: [Double]
    }

    public struct Memory: Codable, Sendable, Equatable {
        public var total: UInt64
        public var used: UInt64
        public var app: UInt64
        public var wired: UInt64
        public var compressed: UInt64
        public var cachedFiles: UInt64
        public var swapUsed: UInt64
        public var swapTotal: UInt64
        public var swapOutRate: Double
        public var pressure: String
        public var usedPercent: Double
    }

    public struct GPU: Codable, Sendable, Equatable {
        public var name: String
        public var utilization: Double
        public var memoryInUse: UInt64
        public var clockMHz: Double?
        public var maxClockMHz: Double?
        public var watts: Double?
    }

    public struct Disk: Codable, Sendable, Equatable {
        public var volumeName: String
        public var total: UInt64
        public var free: UInt64
        public var used: UInt64
        public var usedPercent: Double
        public var readRate: Double
        public var writeRate: Double
        public var readSinceLaunch: UInt64
        public var writtenSinceLaunch: UInt64
    }

    public struct WiFi: Codable, Sendable, Equatable {
        public var ssid: String?
        public var rssi: Int?
        public var noise: Int?
        public var channel: Int?
        public var band: String?
        public var transmitRateMbps: Double?
    }

    public struct Network: Codable, Sendable, Equatable {
        public var inRate: Double
        public var outRate: Double
        public var receivedSinceLaunch: UInt64
        public var sentSinceLaunch: UInt64
        public var wifi: WiFi?
    }

    public struct Battery: Codable, Sendable, Equatable {
        public var percent: Double
        public var isCharging: Bool
        public var isPluggedIn: Bool
        public var isFullyCharged: Bool
        public var timeRemaining: TimeInterval?
        public var timeToFull: TimeInterval?
        public var batteryPower: Double
        public var systemPower: Double?
        public var adapterInputPower: Double?
        public var adapterWatts: Int?
        public var cycleCount: Int
        public var designCycleCount: Int?
        public var health: Double?
        public var temperature: Double?
        public var chargeRate: Double?
        public var hold: String?
        public var drainsWhilePluggedIn: Bool
    }

    public struct Power: Codable, Sendable, Equatable {
        public var systemWatts: Double?
        public var cpuWatts: Double?
        public var gpuWatts: Double?
        public var aneWatts: Double?
        public var dramWatts: Double?
    }

    public struct Fan: Codable, Sendable, Equatable {
        public var name: String
        public var rpm: Double
        public var minRPM: Double?
        public var maxRPM: Double?
    }

    public struct Sensors: Codable, Sendable, Equatable {
        public var cpuTemperature: Double?
        public var gpuTemperature: Double?
        public var batteryTemperature: Double?
        public var thermal: String
        public var fans: [Fan]
    }

    public struct ProcessCounts: Codable, Sendable, Equatable {
        public var total: Int
        public var apps: Int
        public var restricted: Int
    }

    public struct App: Codable, Sendable, Equatable {
        public var id: String
        public var name: String
        public var kind: String
        public var processes: Int
        public var cpu: Double
        public var memory: UInt64
        public var gpu: Double
        public var diskRead: Double
        public var diskWrite: Double
        public var netIn: Double
        public var netOut: Double
        public var powerWatts: Double
        public var neuralMemory: UInt64
        public var pCoreShare: Double?
    }

    public struct DiagnosisSummary: Codable, Sendable, Equatable {
        public var severity: String
        public var headline: String
        public var summary: String
    }

    public struct Alert: Codable, Sendable, Equatable {
        public var id: String
        public var severity: String
        public var title: String
        public var detail: String
        public var evidence: [String]
        public var source: String
    }

    public var schema: Int
    public var version: String
    public var date: Date
    public var uptime: TimeInterval
    public var host: WebDashboardHostInfo
    public var cpu: CPU
    public var memory: Memory
    public var gpu: GPU?
    public var disk: Disk
    public var network: Network
    public var battery: Battery?
    public var power: Power
    public var sensors: Sensors
    public var processes: ProcessCounts
    public var apps: [App]
    public var diagnosis: DiagnosisSummary
    public var alerts: [Alert]

    public init(
        snapshot: SystemSnapshot,
        host: WebDashboardHostInfo = .current(),
        version: String = WebDashboard.version,
        diagnosis: Diagnosis? = nil,
        activeAlerts: [AppAlert] = []
    ) {
        self.schema = WebDashboard.schema
        self.version = version
        self.date = snapshot.date
        self.uptime = WebDashboard.finite(max(0, snapshot.uptime), decimals: 0)
        self.host = host

        let perCore = snapshot.cpu.perCore.map { WebDashboard.finite($0, decimals: 1) }
        let topology = CoreTopology(clusters: snapshot.cpu.clusters)
        let isClassic = topology.isClassic
        let clusters: [CPUCluster] = snapshot.cpu.clusters.map { cluster in
            let valid = cluster.cpus.clamped(to: 0..<perCore.count)
            let usage: Double = valid.isEmpty ? 0 : perCore[valid].reduce(0, +) / Double(valid.count)
            let clock: Double? = if isClassic {
                switch cluster.kind {
                case .efficiency: WebDashboard.finiteOptional(snapshot.chip.efficiencyMHz, decimals: 0)
                case .performance: WebDashboard.finiteOptional(snapshot.chip.performanceMHz, decimals: 0)
                default: nil
                }
            } else {
                nil
            }
            return CPUCluster(
                name: cluster.name,
                kind: cluster.kind.rawValue,
                count: cluster.count,
                usage: WebDashboard.finite(usage, decimals: 1),
                clockMHz: clock
            )
        }
        self.cpu = CPU(
            total: WebDashboard.finite(snapshot.cpu.total, decimals: 1),
            user: WebDashboard.finite(snapshot.cpu.user, decimals: 1),
            system: WebDashboard.finite(snapshot.cpu.system, decimals: 1),
            idle: WebDashboard.finite(snapshot.cpu.idle, decimals: 1),
            cores: perCore.count,
            perCore: perCore,
            clusters: clusters,
            loadAverage: [
                WebDashboard.finite(snapshot.cpu.loadAverage.0, decimals: 2),
                WebDashboard.finite(snapshot.cpu.loadAverage.1, decimals: 2),
                WebDashboard.finite(snapshot.cpu.loadAverage.2, decimals: 2),
            ]
        )

        let mem = snapshot.memory
        let memPressure: String = switch mem.pressure {
        case .normal: "normal"
        case .warning: "warning"
        case .critical: "critical"
        }
        let memPercent = mem.total > 0 ? Double(mem.used) / Double(mem.total) * 100 : 0
        self.memory = Memory(
            total: mem.total,
            used: mem.used,
            app: mem.app,
            wired: mem.wired,
            compressed: mem.compressed,
            cachedFiles: mem.cachedFiles,
            swapUsed: mem.swapUsed,
            swapTotal: mem.swapTotal,
            swapOutRate: WebDashboard.finite(mem.swapOutRate, decimals: 1),
            pressure: memPressure,
            usedPercent: WebDashboard.finite(memPercent, decimals: 1)
        )

        self.gpu = snapshot.gpu.map { gpu in
            GPU(
                name: gpu.name,
                utilization: WebDashboard.finite(gpu.utilization, decimals: 1),
                memoryInUse: gpu.memoryInUse,
                clockMHz: WebDashboard.finiteOptional(snapshot.chip.gpuMHz, decimals: 0),
                maxClockMHz: WebDashboard.finiteOptional(snapshot.chip.gpuMaxMHz, decimals: 0),
                watts: WebDashboard.finiteOptional(snapshot.chip.gpuWatts, decimals: 2)
            )
        }

        let diskUsed = snapshot.disk.total >= snapshot.disk.free ? snapshot.disk.total - snapshot.disk.free : 0
        let diskUsedPercent = snapshot.disk.total > 0 ? Double(diskUsed) / Double(snapshot.disk.total) * 100 : 0
        self.disk = Disk(
            volumeName: snapshot.disk.volumeName,
            total: snapshot.disk.total,
            free: snapshot.disk.free,
            used: diskUsed,
            usedPercent: WebDashboard.finite(diskUsedPercent, decimals: 1),
            readRate: WebDashboard.finite(snapshot.disk.readRate, decimals: 1),
            writeRate: WebDashboard.finite(snapshot.disk.writeRate, decimals: 1),
            readSinceLaunch: snapshot.disk.readSinceLaunch,
            writtenSinceLaunch: snapshot.disk.writtenSinceLaunch
        )

        self.network = Network(
            inRate: WebDashboard.finite(snapshot.network.inRate, decimals: 1),
            outRate: WebDashboard.finite(snapshot.network.outRate, decimals: 1),
            receivedSinceLaunch: snapshot.network.receivedSinceLaunch,
            sentSinceLaunch: snapshot.network.sentSinceLaunch,
            wifi: snapshot.wifi.map { wifi in
                WiFi(
                    ssid: wifi.ssid,
                    rssi: wifi.rssi,
                    noise: wifi.noise,
                    channel: wifi.channel,
                    band: wifi.band,
                    transmitRateMbps: WebDashboard.finiteOptional(wifi.transmitRateMbps, decimals: 1)
                )
            }
        )

        self.battery = snapshot.battery.map { b in
            Battery(
                percent: WebDashboard.finite(b.percent, decimals: 1),
                isCharging: b.isCharging,
                isPluggedIn: b.isPluggedIn,
                isFullyCharged: b.isFullyCharged,
                timeRemaining: WebDashboard.finiteOptional(b.timeRemaining, decimals: 0),
                timeToFull: WebDashboard.finiteOptional(b.timeToFull, decimals: 0),
                batteryPower: WebDashboard.finite(b.batteryPower, decimals: 2),
                systemPower: WebDashboard.finiteOptional(b.systemPower, decimals: 2),
                adapterInputPower: WebDashboard.finiteOptional(b.adapterInputPower, decimals: 2),
                adapterWatts: b.adapterWatts,
                cycleCount: b.cycleCount,
                designCycleCount: b.designCycleCount,
                health: WebDashboard.finiteOptional(b.health, decimals: 1),
                temperature: WebDashboard.finiteOptional(b.temperature, decimals: 1),
                chargeRate: WebDashboard.finiteOptional(b.chargeRate, decimals: 1),
                hold: b.hold.map(Self.holdLabel),
                drainsWhilePluggedIn: b.drainsWhilePluggedIn
            )
        }

        self.power = Power(
            systemWatts: WebDashboard.finiteOptional(snapshot.battery?.systemPower, decimals: 2),
            cpuWatts: WebDashboard.finiteOptional(snapshot.chip.cpuWatts, decimals: 2),
            gpuWatts: WebDashboard.finiteOptional(snapshot.chip.gpuWatts, decimals: 2),
            aneWatts: WebDashboard.finiteOptional(snapshot.chip.aneWatts, decimals: 2),
            dramWatts: WebDashboard.finiteOptional(snapshot.chip.dramWatts, decimals: 2)
        )

        let thermalKey: String = switch snapshot.thermal {
        case .nominal: "nominal"
        case .fair: "fair"
        case .serious: "serious"
        case .critical: "critical"
        }
        self.sensors = Sensors(
            cpuTemperature: WebDashboard.finiteOptional(snapshot.sensors.cpuTemperature, decimals: 1),
            gpuTemperature: WebDashboard.finiteOptional(snapshot.sensors.gpuTemperature, decimals: 1),
            batteryTemperature: WebDashboard.finiteOptional(snapshot.sensors.batteryTemperature, decimals: 1),
            thermal: thermalKey,
            fans: snapshot.sensors.fans.map { fan in
                Fan(
                    name: fan.name,
                    rpm: WebDashboard.finite(fan.rpm, decimals: 0),
                    minRPM: WebDashboard.finiteOptional(fan.minRPM, decimals: 0),
                    maxRPM: WebDashboard.finiteOptional(fan.maxRPM, decimals: 0)
                )
            }
        )

        self.processes = ProcessCounts(
            total: snapshot.processCount,
            apps: snapshot.apps.count,
            restricted: snapshot.restrictedProcessCount
        )

        self.apps = snapshot.apps
            .sorted { $0.cpuPercent > $1.cpuPercent }
            .prefix(150)
            .map { app in
                App(
                    id: app.id,
                    name: app.name,
                    kind: app.kind.rawValue,
                    processes: app.processes.count,
                    cpu: WebDashboard.finite(app.cpuPercent, decimals: 1),
                    memory: app.memory,
                    gpu: WebDashboard.finite(app.gpuPercent, decimals: 1),
                    diskRead: WebDashboard.finite(app.diskReadRate, decimals: 1),
                    diskWrite: WebDashboard.finite(app.diskWriteRate, decimals: 1),
                    netIn: WebDashboard.finite(app.netInRate, decimals: 1),
                    netOut: WebDashboard.finite(app.netOutRate, decimals: 1),
                    powerWatts: WebDashboard.finite(app.powerWatts, decimals: 2),
                    neuralMemory: app.neuralMemory,
                    pCoreShare: WebDashboard.finiteOptional(app.pCoreShare, decimals: 3)
                )
            }

        let resolvedDiagnosis = diagnosis ?? Diagnostician.diagnose(DiagnosisInput(snapshot: snapshot, recentCPU: [], recentAppCPU: [:]))
        self.diagnosis = DiagnosisSummary(
            severity: Self.severityLabel(resolvedDiagnosis.severity),
            headline: resolvedDiagnosis.headline,
            summary: resolvedDiagnosis.summary
        )

        var combinedAlerts: [Alert] = resolvedDiagnosis.findings.map { finding in
            Alert(
                id: "diag:\(finding.id)",
                severity: Self.severityLabel(finding.severity),
                title: finding.title,
                detail: finding.detail,
                evidence: finding.evidence,
                source: "diagnosis"
            )
        }
        for alert in activeAlerts {
            combinedAlerts.append(Alert(
                id: "alert:\(alert.id.uuidString)",
                severity: "warning",
                title: alert.title,
                detail: alert.detail,
                evidence: [alert.appName],
                source: "alert"
            ))
        }
        self.alerts = combinedAlerts
    }

    private static func severityLabel(_ severity: Diagnosis.Severity) -> String {
        switch severity {
        case .ok: "ok"
        case .info: "info"
        case .warning: "warning"
        case .critical: "critical"
        }
    }

    private static func holdLabel(_ hold: ChargeHold) -> String {
        switch hold {
        case .full: "Fully charged"
        case .optimized: "Optimized Battery Charging"
        case .chargeLimit(let percent): "Charge limit (\(percent)%)"
        case .temperature: "Paused due to temperature"
        case .adapterTooWeak: "Adapter covers Mac load only"
        case .other: "Charging paused"
        }
    }
}

// MARK: - History payload & read-only SQLite reader

public struct WebDashboardHistoryPoint: Codable, Sendable, Equatable {
    public var date: Date
    public var cpu: Double
    public var memory: Double
    public var gpu: Double
    public var diskRead: Double
    public var diskWrite: Double
    public var netIn: Double
    public var netOut: Double
    public var battery: Double?
    public var power: Double?
    public var thermal: Int?
    public var pressure: Int?

    public init(from point: HistoryStore.SystemPoint) {
        self.date = point.date
        self.cpu = WebDashboard.finite(point.cpu, decimals: 1)
        self.memory = WebDashboard.finite(point.memory, decimals: 0)
        self.gpu = WebDashboard.finite(point.gpu, decimals: 1)
        self.diskRead = WebDashboard.finite(point.diskRead, decimals: 1)
        self.diskWrite = WebDashboard.finite(point.diskWrite, decimals: 1)
        self.netIn = WebDashboard.finite(point.netIn, decimals: 1)
        self.netOut = WebDashboard.finite(point.netOut, decimals: 1)
        self.battery = WebDashboard.finiteOptional(point.battery, decimals: 1)
        self.power = WebDashboard.finiteOptional(point.power, decimals: 2)
        self.thermal = point.thermal
        self.pressure = point.pressure
    }
}

public struct WebDashboardHistoryResponse: Codable, Sendable, Equatable {
    public var range: String
    public var available: Bool
    public var points: [WebDashboardHistoryPoint]

    public init(range: String, available: Bool, points: [WebDashboardHistoryPoint]) {
        self.range = range
        self.available = available
        self.points = points
    }
}

/// Strictly read-only reader for Activity+'s SQLite history database.
/// Never creates directories or database files if Activity+.app has not recorded history yet.
public enum WebDashboardHistoryReader {
    public static var defaultDatabaseURL: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Activity+", isDirectory: true)
            .appendingPathComponent("history.sqlite")
    }

    public static func parseRange(_ raw: String?) -> (key: String, range: HistoryStore.Range)? {
        let normalized = raw?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? ""
        switch normalized {
        case "", "24h": return ("24h", .hours24)
        case "12h": return ("12h", .hours12)
        case "7d": return ("7d", .days7)
        case "30d": return ("30d", .days30)
        default: return nil
        }
    }

    public static func read(
        from url: URL = defaultDatabaseURL,
        range: HistoryStore.Range,
        until end: Date = Date()
    ) -> (available: Bool, points: [HistoryStore.SystemPoint]) {
        guard FileManager.default.fileExists(atPath: url.path) else {
            return (false, [])
        }
        var db: OpaquePointer?
        guard sqlite3_open_v2(url.path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK, let db else {
            if let db { sqlite3_close(db) }
            return (false, [])
        }
        defer { sqlite3_close(db) }
        sqlite3_busy_timeout(db, 1000)

        let from = Int(end.timeIntervalSince1970 - range.seconds)
        let bucket = range.bucket
        let fullSQL = """
            SELECT (ts / \(bucket)) * \(bucket) AS b, AVG(cpu), AVG(mem), AVG(gpu), AVG(disk_r), AVG(disk_w),
                   AVG(net_in), AVG(net_out), AVG(battery), AVG(power), MAX(thermal), MAX(pressure)
            FROM system WHERE ts >= \(from) GROUP BY b ORDER BY b
            """
        let legacySQL = """
            SELECT (ts / \(bucket)) * \(bucket) AS b, AVG(cpu), AVG(mem), AVG(gpu), AVG(disk_r), AVG(disk_w),
                   AVG(net_in), AVG(net_out), AVG(battery), AVG(power)
            FROM system WHERE ts >= \(from) GROUP BY b ORDER BY b
            """

        var statement: OpaquePointer?
        var hasExtendedColumns = true
        if sqlite3_prepare_v2(db, fullSQL, -1, &statement, nil) != SQLITE_OK {
            hasExtendedColumns = false
            guard sqlite3_prepare_v2(db, legacySQL, -1, &statement, nil) == SQLITE_OK else {
                return (true, [])
            }
        }
        guard let statement else { return (true, []) }
        defer { sqlite3_finalize(statement) }

        var points: [HistoryStore.SystemPoint] = []
        while sqlite3_step(statement) == SQLITE_ROW {
            func optionalDouble(_ col: Int32) -> Double? {
                sqlite3_column_type(statement, col) == SQLITE_NULL ? nil : sqlite3_column_double(statement, col)
            }
            var point = HistoryStore.SystemPoint(
                date: Date(timeIntervalSince1970: sqlite3_column_double(statement, 0)),
                cpu: sqlite3_column_double(statement, 1),
                memory: sqlite3_column_double(statement, 2),
                gpu: sqlite3_column_double(statement, 3),
                diskRead: sqlite3_column_double(statement, 4),
                diskWrite: sqlite3_column_double(statement, 5),
                netIn: sqlite3_column_double(statement, 6),
                netOut: sqlite3_column_double(statement, 7),
                battery: optionalDouble(8),
                power: optionalDouble(9)
            )
            if hasExtendedColumns {
                point.thermal = optionalDouble(10).map { Int($0) }
                point.pressure = optionalDouble(11).map { Int($0) }
            }
            points.append(point)
        }
        return (true, points)
    }
}

// MARK: - HTTP Router & Responder

/// Pure, strictly read-only HTTP responder for the local web dashboard.
///
/// Routes (GET only):
/// - `GET /` → self-contained HTML dashboard
/// - `GET /api/snapshot` → live `WebDashboardSnapshot` JSON
/// - `GET /api/history?range=12h|24h|7d|30d` → read-only history series JSON
/// - `GET /api/health` → `{ "status": "ok", "version": "..." }`
public struct WebDashboardResponder: Sendable {
    public var token: String?
    public var version: String
    public var refreshInterval: TimeInterval
    public var snapshot: @Sendable () -> WebDashboardSnapshot?
    public var history: @Sendable (HistoryStore.Range) -> (available: Bool, points: [HistoryStore.SystemPoint])

    private static let knownPaths: Set<String> = ["/", "/api/snapshot", "/api/history", "/api/health"]

    public init(
        token: String? = nil,
        version: String = WebDashboard.version,
        refreshInterval: TimeInterval = WebDashboard.defaultInterval,
        snapshot: @escaping @Sendable () -> WebDashboardSnapshot?,
        history: @escaping @Sendable (HistoryStore.Range) -> (available: Bool, points: [HistoryStore.SystemPoint]) = { range in
            WebDashboardHistoryReader.read(range: range)
        }
    ) {
        self.token = token?.isEmpty == true ? nil : token
        self.version = version
        self.refreshInterval = max(0.5, refreshInterval)
        self.snapshot = snapshot
        self.history = history
    }

    public func respond(to request: MiniHTTP.Request) -> MiniHTTP.Response {
        let parsed = Self.parseTarget(request.path)
        let path = parsed.path

        guard Self.knownPaths.contains(path) else {
            return secured(.error(404, "not found"), isHTML: false)
        }

        guard request.method == "GET" else {
            var response = MiniHTTP.Response.error(405, "method not allowed")
            response.headers["allow"] = "GET"
            return secured(response, isHTML: false)
        }

        if let expectedToken = token {
            let candidate = request.bearerToken ?? parsed.query["token"]
            guard let candidate, ShareToken.constantTimeEqual(candidate, expectedToken) else {
                var response = MiniHTTP.Response.error(401, "unauthorized")
                response.headers["www-authenticate"] = "Bearer"
                return secured(response, isHTML: false)
            }
        }

        switch path {
        case "/":
            let page = WebDashboardHTML.render(refreshInterval: refreshInterval, version: version)
            let response = MiniHTTP.Response(
                status: 200,
                headers: ["content-type": "text/html; charset=utf-8"],
                body: Data(page.html.utf8)
            )
            return secured(response, isHTML: true, scriptHash: page.scriptSHA256)

        case "/api/health":
            let body = (try? WebDashboard.encodeJSON(WebDashboardHealth(status: "ok", version: version))) ?? Data()
            return secured(.json(200, body), isHTML: false)

        case "/api/snapshot":
            guard let live = snapshot() else {
                return secured(.error(503, "no snapshot available yet"), isHTML: false)
            }
            guard let body = try? WebDashboard.encodeJSON(live) else {
                return secured(.error(500, "failed to encode snapshot"), isHTML: false)
            }
            return secured(.json(200, body), isHTML: false)

        case "/api/history":
            guard let parsedRange = WebDashboardHistoryReader.parseRange(parsed.query["range"]) else {
                return secured(.error(400, "invalid range; expected 12h, 24h, 7d, or 30d"), isHTML: false)
            }
            let result = history(parsedRange.range)
            let payload = WebDashboardHistoryResponse(
                range: parsedRange.key,
                available: result.available,
                points: result.points.map(WebDashboardHistoryPoint.init(from:))
            )
            guard let body = try? WebDashboard.encodeJSON(payload) else {
                return secured(.error(500, "failed to encode history"), isHTML: false)
            }
            return secured(.json(200, body), isHTML: false)

        default:
            return secured(.error(404, "not found"), isHTML: false)
        }
    }

    private func secured(_ response: MiniHTTP.Response, isHTML: Bool, scriptHash: String? = nil) -> MiniHTTP.Response {
        var r = response
        r.headers["x-content-type-options"] = "nosniff"
        r.headers["cache-control"] = "no-store"
        r.headers["referrer-policy"] = "no-referrer"
        r.headers["x-frame-options"] = "DENY"
        if isHTML, let scriptHash {
            r.headers["content-security-policy"] =
                "default-src 'none'; script-src 'sha256-\(scriptHash)'; style-src 'unsafe-inline'; img-src data:; connect-src 'self'; base-uri 'none'; form-action 'none'; frame-ancestors 'none'"
        } else {
            r.headers["content-security-policy"] = "default-src 'none'; frame-ancestors 'none'"
        }
        return r
    }

    private static func parseTarget(_ target: String) -> (path: String, query: [String: String]) {
        if let components = URLComponents(string: target) {
            var query: [String: String] = [:]
            for item in components.queryItems ?? [] {
                if let value = item.value { query[item.name] = value }
            }
            let path = components.path.isEmpty ? "/" : components.path
            return (path, query)
        }
        let path = target.split(separator: "?", maxSplits: 1).first.map(String.init) ?? target
        return (path.isEmpty ? "/" : path, [:])
    }
}

// MARK: - Self-contained HTML Dashboard

public enum WebDashboardHTML {
    public struct RenderedPage: Sendable {
        public let html: String
        public let scriptSHA256: String
    }

    public static func render(refreshInterval: TimeInterval, version: String) -> RenderedPage {
        let refreshMs = max(500, Int((refreshInterval * 1000).rounded()))
        let escapedVersion = escapeHTML(version)
        let script = Self.dashboardScript
        let scriptDigest = SHA256.hash(data: Data(script.utf8))
        let scriptSHA256 = Data(scriptDigest).base64EncodedString()

        let html = """
        <!DOCTYPE html>
        <html lang="en">
        <head>
        <meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <meta name="color-scheme" content="light dark">
        <meta name="aplus-refresh-ms" content="\(refreshMs)">
        <title>Activity+ Dashboard</title>
        <link rel="icon" href="data:image/svg+xml,%3Csvg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 32 32'%3E%3Crect width='32' height='32' rx='8' fill='%231677ff'/%3E%3Cpath d='M5 17h5l3-8 5 14 3-6h6' fill='none' stroke='%23fff' stroke-width='2.6' stroke-linecap='round' stroke-linejoin='round'/%3E%3C/svg%3E">
        <style>
        :root {
          color-scheme: light dark;
          --bg: #f5f5f7;
          --surface: #ffffff;
          --surface-subtle: #f0f1f4;
          --border: rgba(15, 23, 42, 0.08);
          --text: #111827;
          --text-secondary: #525b6a;
          --text-muted: #7b8494;
          --accent: #0071e3;
          --green: #16a34a;
          --amber: #d97706;
          --red: #dc2626;
          --purple: #7c3aed;
          --teal: #0d9488;
          --indigo: #4f46e5;
          --shadow: 0 1px 2px rgba(15, 23, 42, 0.04), 0 6px 20px rgba(15, 23, 42, 0.03);
          --radius: 14px;
        }
        @media (prefers-color-scheme: dark) {
          :root {
            --bg: #101114;
            --surface: #181a1f;
            --surface-subtle: #22252c;
            --border: rgba(255, 255, 255, 0.08);
            --text: #f3f4f6;
            --text-secondary: #a1a8b6;
            --text-muted: #747c8c;
            --accent: #3b9eff;
            --green: #22c55e;
            --amber: #f59e0b;
            --red: #f87171;
            --purple: #a78bfa;
            --teal: #2dd4bf;
            --indigo: #818cf8;
            --shadow: 0 1px 2px rgba(0, 0, 0, 0.25);
          }
        }
        * { box-sizing: border-box; }
        html, body { margin: 0; padding: 0; background: var(--bg); color: var(--text); }
        body {
          font-family: -apple-system, BlinkMacSystemFont, "SF Pro Text", "Helvetica Neue", system-ui, sans-serif;
          font-size: 14px;
          line-height: 1.45;
          -webkit-font-smoothing: antialiased;
        }
        .num { font-variant-numeric: tabular-nums; }
        .mono { font-family: "SF Mono", ui-monospace, Menlo, monospace; }
        .wrap { max-width: 1320px; margin: 0 auto; padding: 18px 16px 40px; }
        header.topbar {
          display: flex;
          flex-wrap: wrap;
          align-items: center;
          justify-content: space-between;
          gap: 12px;
          margin-bottom: 18px;
          padding: 14px 18px;
          background: var(--surface);
          border: 1px solid var(--border);
          border-radius: var(--radius);
          box-shadow: var(--shadow);
        }
        .brand { display: flex; align-items: center; gap: 11px; min-width: 0; }
        .brand-mark {
          width: 30px; height: 30px; border-radius: 8px;
          background: var(--accent); display: grid; place-items: center; flex: 0 0 auto;
        }
        .brand-title { font-size: 16px; font-weight: 650; letter-spacing: -0.015em; }
        .brand-sub { font-size: 12px; color: var(--text-secondary); white-space: nowrap; overflow: hidden; text-overflow: ellipsis; max-width: 65vw; }
        .controls { display: flex; flex-wrap: wrap; align-items: center; gap: 8px; }
        .pill {
          display: inline-flex; align-items: center; gap: 6px;
          padding: 5px 10px; border-radius: 999px;
          background: var(--surface-subtle); color: var(--text-secondary);
          font-size: 12px; font-weight: 500;
        }
        .dot { width: 8px; height: 8px; border-radius: 999px; background: var(--text-muted); }
        .dot.live { background: var(--green); box-shadow: 0 0 0 3px color-mix(in srgb, var(--green) 20%, transparent); }
        .dot.paused { background: var(--amber); }
        .dot.error { background: var(--red); }
        button.btn {
          appearance: none; border: 1px solid var(--border); background: var(--surface-subtle);
          color: var(--text); border-radius: 9px; padding: 6px 11px;
          font: inherit; font-size: 12.5px; font-weight: 500; cursor: pointer;
          transition: background 120ms ease, border-color 120ms ease;
        }
        button.btn:hover { background: color-mix(in srgb, var(--surface-subtle) 75%, var(--accent) 12%); border-color: color-mix(in srgb, var(--accent) 40%, var(--border)); }
        button.btn.active { background: var(--accent); color: #fff; border-color: transparent; }

        .alerts { display: flex; flex-direction: column; gap: 8px; margin-bottom: 16px; }
        .alerts.hidden { display: none; }
        .alert-card {
          background: var(--surface); border: 1px solid var(--border); border-left: 4px solid var(--amber);
          border-radius: 12px; padding: 11px 14px; box-shadow: var(--shadow);
        }
        .alert-card.critical { border-left-color: var(--red); }
        .alert-card.info { border-left-color: var(--accent); }
        .alert-title { font-weight: 600; font-size: 13.5px; margin-bottom: 2px; }
        .alert-detail { color: var(--text-secondary); font-size: 12.5px; }
        .alert-evidence { display: flex; flex-wrap: wrap; gap: 6px; margin-top: 6px; }
        .chip {
          font-size: 11.5px; padding: 2px 8px; border-radius: 999px;
          background: var(--surface-subtle); color: var(--text-secondary);
        }

        .grid {
          display: grid;
          grid-template-columns: repeat(auto-fit, minmax(290px, 1fr));
          gap: 14px;
          margin-bottom: 16px;
        }
        .card {
          background: var(--surface);
          border: 1px solid var(--border);
          border-radius: var(--radius);
          padding: 15px 16px;
          box-shadow: var(--shadow);
          display: flex;
          flex-direction: column;
          gap: 10px;
          min-width: 0;
        }
        .card-head { display: flex; align-items: baseline; justify-content: space-between; gap: 8px; }
        .card-label { font-size: 12px; font-weight: 600; text-transform: uppercase; letter-spacing: 0.04em; color: var(--text-secondary); }
        .badge {
          font-size: 11px; font-weight: 600; padding: 2px 8px; border-radius: 999px;
          background: var(--surface-subtle); color: var(--text-secondary);
        }
        .badge.ok { background: color-mix(in srgb, var(--green) 15%, transparent); color: var(--green); }
        .badge.warn { background: color-mix(in srgb, var(--amber) 16%, transparent); color: var(--amber); }
        .badge.crit { background: color-mix(in srgb, var(--red) 16%, transparent); color: var(--red); }
        .big-row { display: flex; align-items: baseline; justify-content: space-between; gap: 10px; flex-wrap: wrap; }
        .big { font-size: 28px; font-weight: 650; letter-spacing: -0.025em; line-height: 1.1; }
        .sub { font-size: 12.5px; color: var(--text-secondary); }
        .spark { width: 100%; height: 48px; display: block; overflow: visible; }
        .meta-grid { display: grid; grid-template-columns: repeat(2, minmax(0, 1fr)); gap: 6px 12px; font-size: 12.5px; }
        .kv { display: flex; justify-content: space-between; gap: 6px; min-width: 0; }
        .kv .k { color: var(--text-secondary); white-space: nowrap; }
        .kv .v { font-weight: 550; text-align: right; overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
        .bar-track { height: 7px; border-radius: 999px; background: var(--surface-subtle); overflow: hidden; display: flex; gap: 1px; }
        .bar-seg { height: 100%; transition: width 260ms ease; }
        .cluster-list { display: flex; flex-direction: column; gap: 5px; }
        .cluster-row { display: grid; grid-template-columns: 78px 1fr 48px; align-items: center; gap: 8px; font-size: 12px; }
        .cluster-name { color: var(--text-secondary); overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }

        .section-card {
          background: var(--surface); border: 1px solid var(--border);
          border-radius: var(--radius); padding: 16px; box-shadow: var(--shadow);
          margin-bottom: 16px;
        }
        .section-head {
          display: flex; flex-wrap: wrap; align-items: center; justify-content: space-between;
          gap: 10px; margin-bottom: 12px;
        }
        .section-title { font-size: 15px; font-weight: 650; letter-spacing: -0.01em; }
        .seg-group { display: inline-flex; flex-wrap: wrap; gap: 4px; background: var(--surface-subtle); padding: 3px; border-radius: 10px; }
        .seg-group button {
          appearance: none; border: none; background: transparent; color: var(--text-secondary);
          padding: 4px 10px; border-radius: 7px; font: inherit; font-size: 12px; font-weight: 550; cursor: pointer;
        }
        .seg-group button.active { background: var(--surface); color: var(--text); box-shadow: 0 1px 2px rgba(0, 0, 0, 0.08); }

        #history-section.hidden { display: none; }
        .history-wrap { position: relative; }
        .history-svg { width: 100%; height: 190px; display: block; }
        .history-axis { display: flex; justify-content: space-between; font-size: 11px; color: var(--text-muted); margin-top: 4px; }
        .history-readout { font-size: 12px; color: var(--text-secondary); min-height: 18px; }

        .table-tools { display: flex; flex-wrap: wrap; align-items: center; gap: 8px; }
        input.search {
          border: 1px solid var(--border); background: var(--surface-subtle); color: var(--text);
          border-radius: 9px; padding: 6px 10px; font: inherit; font-size: 13px; min-width: 190px;
        }
        input.search:focus { outline: 2px solid color-mix(in srgb, var(--accent) 45%, transparent); outline-offset: 0; }
        label.toggle { display: inline-flex; align-items: center; gap: 6px; font-size: 12.5px; color: var(--text-secondary); cursor: pointer; user-select: none; }
        .table-scroll { overflow-x: auto; -webkit-overflow-scrolling: touch; }
        table { width: 100%; border-collapse: collapse; min-width: 680px; }
        th, td { padding: 9px 10px; text-align: right; border-bottom: 1px solid var(--border); font-size: 13px; }
        th:first-child, td:first-child { text-align: left; }
        th {
          font-size: 11.5px; font-weight: 600; text-transform: uppercase; letter-spacing: 0.03em;
          color: var(--text-secondary); user-select: none; cursor: pointer; white-space: nowrap;
        }
        th:hover { color: var(--text); }
        th.sorted { color: var(--accent); }
        tbody tr:hover { background: color-mix(in srgb, var(--surface-subtle) 60%, transparent); }
        .app-cell { display: flex; align-items: center; gap: 7px; font-weight: 550; }
        .kind-tag {
          font-size: 10px; text-transform: uppercase; letter-spacing: 0.04em;
          padding: 1px 5px; border-radius: 5px; background: var(--surface-subtle); color: var(--text-muted); font-weight: 600;
        }
        footer.foot {
          display: flex; flex-wrap: wrap; justify-content: space-between; gap: 8px;
          color: var(--text-muted); font-size: 12px; padding: 4px 2px;
        }
        @media (max-width: 640px) {
          .wrap { padding: 12px 10px 28px; }
          header.topbar { padding: 12px; }
          .big { font-size: 24px; }
          input.search { width: 100%; min-width: 0; }
        }
        </style>
        </head>
        <body>
        <div class="wrap">
          <header class="topbar">
            <div class="brand">
              <div class="brand-mark" aria-hidden="true">
                <svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="#fff" stroke-width="2.4" stroke-linecap="round" stroke-linejoin="round">
                  <path d="M2 13h4l3-7 4 12 3-5h6"/>
                </svg>
              </div>
              <div style="min-width:0">
                <div class="brand-title">Activity+ <span id="host-name" style="font-weight:500;color:var(--text-secondary)"></span></div>
                <div class="brand-sub" id="host-meta">Connecting…</div>
              </div>
            </div>
            <div class="controls">
              <span class="pill" id="status-pill"><span class="dot" id="status-dot"></span><span id="status-text">Connecting</span></span>
              <span class="pill num" id="uptime-pill">Uptime –</span>
              <button class="btn" id="pause-btn" type="button">Pause</button>
              <button class="btn" id="refresh-btn" type="button">Refresh</button>
            </div>
          </header>

          <section class="alerts hidden" id="alerts-section" aria-label="Active alerts and slowness hints"></section>

          <main class="grid" id="cards-grid">
            <article class="card" id="card-cpu">
              <div class="card-head"><span class="card-label">CPU</span><span class="badge num" id="cpu-cores">–</span></div>
              <div class="big-row"><span class="big num" id="cpu-total">–</span><span class="sub num" id="cpu-split">–</span></div>
              <svg class="spark" id="spark-cpu" viewBox="0 0 240 48" preserveAspectRatio="none"></svg>
              <div class="cluster-list" id="cpu-clusters"></div>
              <div class="meta-grid">
                <div class="kv"><span class="k">Load avg</span><span class="v num" id="cpu-load">–</span></div>
                <div class="kv"><span class="k">Processes</span><span class="v num" id="proc-count">–</span></div>
              </div>
            </article>

            <article class="card" id="card-memory">
              <div class="card-head"><span class="card-label">Memory</span><span class="badge" id="mem-pressure">–</span></div>
              <div class="big-row"><span class="big num" id="mem-used">–</span><span class="sub num" id="mem-total">–</span></div>
              <div class="bar-track" id="mem-bar" aria-label="Memory breakdown">
                <div class="bar-seg" id="mem-seg-app" style="background:var(--accent);width:0%"></div>
                <div class="bar-seg" id="mem-seg-wired" style="background:var(--amber);width:0%"></div>
                <div class="bar-seg" id="mem-seg-comp" style="background:var(--purple);width:0%"></div>
              </div>
              <svg class="spark" id="spark-mem" viewBox="0 0 240 48" preserveAspectRatio="none"></svg>
              <div class="meta-grid">
                <div class="kv"><span class="k">App</span><span class="v num" id="mem-app">–</span></div>
                <div class="kv"><span class="k">Wired</span><span class="v num" id="mem-wired">–</span></div>
                <div class="kv"><span class="k">Compressed</span><span class="v num" id="mem-comp">–</span></div>
                <div class="kv"><span class="k">Swap</span><span class="v num" id="mem-swap">–</span></div>
              </div>
            </article>

            <article class="card" id="card-gpu">
              <div class="card-head"><span class="card-label">GPU</span><span class="badge" id="gpu-name">–</span></div>
              <div class="big-row"><span class="big num" id="gpu-util">–</span><span class="sub num" id="gpu-mem">–</span></div>
              <svg class="spark" id="spark-gpu" viewBox="0 0 240 48" preserveAspectRatio="none"></svg>
              <div class="meta-grid">
                <div class="kv"><span class="k">Clock</span><span class="v num" id="gpu-clock">–</span></div>
                <div class="kv"><span class="k">Power</span><span class="v num" id="gpu-watts">–</span></div>
              </div>
            </article>

            <article class="card" id="card-disk">
              <div class="card-head"><span class="card-label">Disk</span><span class="badge num" id="disk-free-badge">–</span></div>
              <div class="big-row"><span class="big num" id="disk-rates">–</span><span class="sub" id="disk-vol">–</span></div>
              <div class="bar-track"><div class="bar-seg" id="disk-used-bar" style="background:var(--teal);width:0%"></div></div>
              <svg class="spark" id="spark-disk" viewBox="0 0 240 48" preserveAspectRatio="none"></svg>
              <div class="meta-grid">
                <div class="kv"><span class="k">Read</span><span class="v num" id="disk-read">–</span></div>
                <div class="kv"><span class="k">Write</span><span class="v num" id="disk-write">–</span></div>
                <div class="kv"><span class="k">Free</span><span class="v num" id="disk-free">–</span></div>
                <div class="kv"><span class="k">Total</span><span class="v num" id="disk-total">–</span></div>
              </div>
            </article>

            <article class="card" id="card-network">
              <div class="card-head"><span class="card-label">Network</span><span class="badge" id="net-wifi-badge">–</span></div>
              <div class="big-row"><span class="big num" id="net-in">–</span><span class="sub num" id="net-out">–</span></div>
              <svg class="spark" id="spark-net" viewBox="0 0 240 48" preserveAspectRatio="none"></svg>
              <div class="meta-grid">
                <div class="kv"><span class="k">Wi-Fi</span><span class="v" id="net-ssid">–</span></div>
                <div class="kv"><span class="k">Signal</span><span class="v num" id="net-rssi">–</span></div>
                <div class="kv"><span class="k">Link</span><span class="v num" id="net-rate">–</span></div>
                <div class="kv"><span class="k">Channel</span><span class="v num" id="net-channel">–</span></div>
              </div>
            </article>

            <article class="card" id="card-power">
              <div class="card-head"><span class="card-label" id="power-card-label">Battery &amp; Power</span><span class="badge" id="bat-state">–</span></div>
              <div class="big-row"><span class="big num" id="bat-main">–</span><span class="sub num" id="bat-sub">–</span></div>
              <svg class="spark" id="spark-power" viewBox="0 0 240 48" preserveAspectRatio="none"></svg>
              <div class="meta-grid" id="power-meta">
                <div class="kv"><span class="k" id="pwr-k1">System</span><span class="v num" id="pwr-sys">–</span></div>
                <div class="kv"><span class="k" id="pwr-k2">Battery flow</span><span class="v num" id="pwr-bat">–</span></div>
                <div class="kv"><span class="k" id="pwr-k3">Health</span><span class="v num" id="bat-health">–</span></div>
                <div class="kv"><span class="k" id="pwr-k4">Cycles</span><span class="v num" id="bat-cycles">–</span></div>
              </div>
            </article>

            <article class="card" id="card-thermal">
              <div class="card-head"><span class="card-label">Temperatures &amp; Fans</span><span class="badge" id="thermal-badge">–</span></div>
              <div class="big-row"><span class="big num" id="temp-cpu">–</span><span class="sub num" id="temp-gpu">–</span></div>
              <svg class="spark" id="spark-temp" viewBox="0 0 240 48" preserveAspectRatio="none"></svg>
              <div class="meta-grid" id="fans-grid">
                <div class="kv"><span class="k">Battery</span><span class="v num" id="temp-bat">–</span></div>
                <div class="kv"><span class="k">Fans</span><span class="v num" id="fans-summary">–</span></div>
              </div>
            </article>
          </main>

          <section class="section-card hidden" id="history-section">
            <div class="section-head">
              <div>
                <div class="section-title">History</div>
                <div class="history-readout num" id="history-readout">From Activity+ local history database</div>
              </div>
              <div style="display:flex;flex-wrap:wrap;gap:8px;align-items:center">
                <div class="seg-group" id="history-metrics" role="group" aria-label="History metric">
                  <button type="button" data-metric="cpu" class="active">CPU</button>
                  <button type="button" data-metric="memory">Memory</button>
                  <button type="button" data-metric="gpu">GPU</button>
                  <button type="button" data-metric="disk">Disk</button>
                  <button type="button" data-metric="network">Network</button>
                  <button type="button" data-metric="power">Power</button>
                </div>
                <div class="seg-group" id="history-ranges" role="group" aria-label="History range">
                  <button type="button" data-range="12h">12h</button>
                  <button type="button" data-range="24h" class="active">24h</button>
                  <button type="button" data-range="7d">7d</button>
                </div>
              </div>
            </div>
            <div class="history-wrap">
              <svg class="history-svg" id="history-svg" viewBox="0 0 900 190" preserveAspectRatio="none"></svg>
              <div class="history-axis num"><span id="history-start"></span><span id="history-mid"></span><span id="history-end"></span></div>
            </div>
          </section>

          <section class="section-card">
            <div class="section-head">
              <div class="section-title">Top Apps <span class="sub num" id="apps-count"></span></div>
              <div class="table-tools">
                <input class="search" id="app-search" type="search" placeholder="Filter apps…" autocomplete="off" spellcheck="false">
                <label class="toggle"><input type="checkbox" id="show-system" checked> Show system</label>
              </div>
            </div>
            <div class="table-scroll">
              <table id="apps-table">
                <thead>
                  <tr>
                    <th data-sort="name">App</th>
                    <th data-sort="processes">Procs</th>
                    <th data-sort="cpu" class="sorted">CPU ↓</th>
                    <th data-sort="memory">Memory</th>
                    <th data-sort="gpu">GPU</th>
                    <th data-sort="disk">Disk I/O</th>
                    <th data-sort="network">Network</th>
                    <th data-sort="powerWatts">Power</th>
                  </tr>
                </thead>
                <tbody id="apps-body">
                  <tr><td colspan="8" style="text-align:center;color:var(--text-muted);padding:20px">Waiting for first sample…</td></tr>
                </tbody>
              </table>
            </div>
          </section>

          <footer class="foot">
            <span>Activity+ v\(escapedVersion) · Read-only local dashboard</span>
            <span class="num" id="last-updated">–</span>
          </footer>
        </div>
        <script>\(script)</script>
        </body>
        </html>
        """
        return RenderedPage(html: html, scriptSHA256: scriptSHA256)
    }

    private static func escapeHTML(_ text: String) -> String {
        text
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }

    private static let dashboardScript = #"""
(function () {
  "use strict";

  const refreshMeta = document.querySelector('meta[name="aplus-refresh-ms"]');
  const refreshMs = Math.max(500, parseInt(refreshMeta ? refreshMeta.content : "2000", 10) || 2000);
  const urlParams = new URLSearchParams(window.location.search);
  const authToken = urlParams.get("token");

  const state = {
    paused: false,
    sortKey: "cpu",
    sortAsc: false,
    filter: "",
    showSystem: true,
    latest: null,
    historyRange: "24h",
    historyMetric: "cpu",
    historyPoints: [],
    series: {
      cpu: [],
      mem: [],
      gpu: [],
      diskR: [],
      diskW: [],
      netIn: [],
      netOut: [],
      power: [],
      temp: []
    },
    maxPoints: 60,
    timer: null,
    historyTimer: null,
    inFlight: false
  };

  function $(id) { return document.getElementById(id); }

  function apiHeaders() {
    const h = { "Accept": "application/json" };
    if (authToken) h["Authorization"] = "Bearer " + authToken;
    return h;
  }

  function pushSeries(arr, val) {
    arr.push(Number.isFinite(val) ? val : 0);
    if (arr.length > state.maxPoints) arr.shift();
  }

  function fmtPercent(v, dec) {
    if (v == null || !Number.isFinite(v)) return "–";
    return v.toFixed(dec == null ? 1 : dec) + "%";
  }

  function fmtBytes(bytes, binary) {
    if (bytes == null || !Number.isFinite(bytes)) return "–";
    const base = binary ? 1024 : 1000;
    const units = binary ? ["B", "KB", "MB", "GB", "TB"] : ["B", "KB", "MB", "GB", "TB"];
    let val = Math.max(0, bytes);
    let idx = 0;
    while (val >= base && idx < units.length - 1) { val /= base; idx++; }
    const dec = idx === 0 ? 0 : (val >= 100 ? 0 : (val >= 10 ? 1 : 2));
    return val.toFixed(dec) + " " + units[idx];
  }

  function fmtRate(bps) {
    if (bps == null || !Number.isFinite(bps)) return "–";
    if (bps < 100) return "0 B/s";
    return fmtBytes(bps, false) + "/s";
  }

  function fmtWatts(w) {
    if (w == null || !Number.isFinite(w)) return "–";
    return (Math.abs(w) >= 10 ? w.toFixed(1) : w.toFixed(2)) + " W";
  }

  function fmtTemp(c) {
    if (c == null || !Number.isFinite(c)) return "–";
    return c.toFixed(1) + "°C";
  }

  function fmtDuration(sec) {
    if (sec == null || !Number.isFinite(sec) || sec < 0) return "–";
    const s = Math.floor(sec);
    const d = Math.floor(s / 86400);
    const h = Math.floor((s % 86400) / 3600);
    const m = Math.floor((s % 3600) / 60);
    if (d > 0) return d + "d " + h + "h";
    if (h > 0) return h + "h " + m + "m";
    return Math.max(1, m) + "m";
  }

  function setStatus(kind, label) {
    const dot = $("status-dot");
    dot.className = "dot " + kind;
    $("status-text").textContent = label;
  }

  function setBadge(el, text, tone) {
    el.textContent = text;
    el.className = "badge" + (tone ? " " + tone : "");
  }

  function renderSpark(svg, seriesList, colors, fixedMax) {
    const w = 240, h = 48, pad = 2;
    let maxVal = fixedMax || 0;
    if (!fixedMax) {
      for (const s of seriesList) {
        for (const v of s) if (v > maxVal) maxVal = v;
      }
      maxVal = Math.max(maxVal * 1.15, 1);
    }
    while (svg.firstChild) svg.removeChild(svg.firstChild);
    const ns = "http://www.w3.org/2000/svg";
    seriesList.forEach((vals, idx) => {
      if (!vals.length) return;
      const color = colors[idx] || "var(--accent)";
      const n = Math.max(vals.length, 2);
      const pts = vals.map((v, i) => {
        const x = vals.length === 1 ? w : (i / (n - 1)) * w;
        const clamped = Math.max(0, Math.min(maxVal, v));
        const y = h - pad - (clamped / maxVal) * (h - pad * 2);
        return [x.toFixed(1), y.toFixed(1)];
      });
      if (idx === 0) {
        const area = document.createElementNS(ns, "polygon");
        const firstX = pts[0][0], lastX = pts[pts.length - 1][0];
        area.setAttribute("points", firstX + "," + h + " " + pts.map(p => p.join(",")).join(" ") + " " + lastX + "," + h);
        area.setAttribute("fill", color);
        area.setAttribute("fill-opacity", "0.14");
        svg.appendChild(area);
      }
      const line = document.createElementNS(ns, "polyline");
      line.setAttribute("points", pts.map(p => p.join(",")).join(" "));
      line.setAttribute("fill", "none");
      line.setAttribute("stroke", color);
      line.setAttribute("stroke-width", idx === 0 ? "2" : "1.6");
      line.setAttribute("stroke-linejoin", "round");
      line.setAttribute("stroke-linecap", "round");
      if (idx > 0) line.setAttribute("stroke-dasharray", "3 2");
      svg.appendChild(line);
    });
  }

  function renderAlerts(alerts) {
    const box = $("alerts-section");
    while (box.firstChild) box.removeChild(box.firstChild);
    if (!alerts || !alerts.length) {
      box.classList.add("hidden");
      return;
    }
    box.classList.remove("hidden");
    for (const a of alerts) {
      const card = document.createElement("div");
      card.className = "alert-card " + (a.severity === "critical" ? "critical" : (a.severity === "info" ? "info" : "warning"));
      const t = document.createElement("div");
      t.className = "alert-title";
      t.textContent = a.title;
      const d = document.createElement("div");
      d.className = "alert-detail";
      d.textContent = a.detail;
      card.appendChild(t);
      card.appendChild(d);
      if (a.evidence && a.evidence.length) {
        const ev = document.createElement("div");
        ev.className = "alert-evidence";
        for (const item of a.evidence) {
          const c = document.createElement("span");
          c.className = "chip";
          c.textContent = item;
          ev.appendChild(c);
        }
        card.appendChild(ev);
      }
      box.appendChild(card);
    }
  }

  function renderSnapshot(s) {
    state.latest = s;

    $("host-name").textContent = s.host ? "· " + s.host.name : "";
    const metaParts = [];
    if (s.host) {
      if (s.host.model) metaParts.push(s.host.model);
      if (s.host.chip) metaParts.push(s.host.chip);
      if (s.host.osVersion) metaParts.push("macOS " + s.host.osVersion.replace(/^Version\s+/i, ""));
    }
    $("host-meta").textContent = metaParts.join(" · ");
    $("uptime-pill").textContent = "Uptime " + fmtDuration(s.uptime);
    $("last-updated").textContent = "Updated " + new Date(s.date).toLocaleTimeString();

    renderAlerts(s.alerts);

    // CPU
    $("cpu-total").textContent = fmtPercent(s.cpu.total, 1);
    $("cpu-split").textContent = "User " + fmtPercent(s.cpu.user, 1) + " · Sys " + fmtPercent(s.cpu.system, 1);
    $("cpu-cores").textContent = s.cpu.cores + " cores";
    $("cpu-load").textContent = (s.cpu.loadAverage || []).map(v => v.toFixed(2)).join(" / ");
    $("proc-count").textContent = s.processes.total + " (" + s.processes.apps + " apps)";
    pushSeries(state.series.cpu, s.cpu.total);
    renderSpark($("spark-cpu"), [state.series.cpu], ["var(--accent)"], 100);

    const clusterBox = $("cpu-clusters");
    while (clusterBox.firstChild) clusterBox.removeChild(clusterBox.firstChild);
    for (const cl of (s.cpu.clusters || [])) {
      const row = document.createElement("div");
      row.className = "cluster-row";
      const nm = document.createElement("span");
      nm.className = "cluster-name";
      nm.textContent = cl.name + " (" + cl.count + ")";
      const track = document.createElement("div");
      track.className = "bar-track";
      const seg = document.createElement("div");
      seg.className = "bar-seg";
      seg.style.width = Math.max(0, Math.min(100, cl.usage)) + "%";
      seg.style.background = cl.kind === "efficiency" ? "var(--teal)" : "var(--accent)";
      track.appendChild(seg);
      const val = document.createElement("span");
      val.className = "num";
      val.style.textAlign = "right";
      val.textContent = cl.clockMHz ? Math.round(cl.usage) + "% · " + (cl.clockMHz / 1000).toFixed(1) + "G" : fmtPercent(cl.usage, 0);
      row.appendChild(nm);
      row.appendChild(track);
      row.appendChild(val);
      clusterBox.appendChild(row);
    }

    // Memory
    const mem = s.memory;
    $("mem-used").textContent = fmtBytes(mem.used, true);
    $("mem-total").textContent = "of " + fmtBytes(mem.total, true) + " (" + fmtPercent(mem.usedPercent, 0) + ")";
    const pTone = mem.pressure === "critical" ? "crit" : (mem.pressure === "warning" ? "warn" : "ok");
    const pLabel = mem.pressure === "critical" ? "Critical" : (mem.pressure === "warning" ? "Elevated" : "Normal");
    setBadge($("mem-pressure"), pLabel, pTone);
    if (mem.total > 0) {
      $("mem-seg-app").style.width = (mem.app / mem.total * 100).toFixed(1) + "%";
      $("mem-seg-wired").style.width = (mem.wired / mem.total * 100).toFixed(1) + "%";
      $("mem-seg-comp").style.width = (mem.compressed / mem.total * 100).toFixed(1) + "%";
    }
    $("mem-app").textContent = fmtBytes(mem.app, true);
    $("mem-wired").textContent = fmtBytes(mem.wired, true);
    $("mem-comp").textContent = fmtBytes(mem.compressed, true);
    $("mem-swap").textContent = mem.swapUsed > 0 ? fmtBytes(mem.swapUsed, true) : "0 B";
    pushSeries(state.series.mem, mem.usedPercent);
    renderSpark($("spark-mem"), [state.series.mem], ["var(--purple)"], 100);

    // GPU
    if (s.gpu) {
      $("gpu-name").textContent = s.gpu.name;
      $("gpu-util").textContent = fmtPercent(s.gpu.utilization, 1);
      $("gpu-mem").textContent = s.gpu.memoryInUse > 0 ? fmtBytes(s.gpu.memoryInUse, true) + " in use" : "Idle";
      $("gpu-clock").textContent = s.gpu.clockMHz != null
        ? Math.round(s.gpu.clockMHz) + (s.gpu.maxClockMHz ? " / " + Math.round(s.gpu.maxClockMHz) : "") + " MHz"
        : "–";
      $("gpu-watts").textContent = fmtWatts(s.gpu.watts);
      pushSeries(state.series.gpu, s.gpu.utilization);
      renderSpark($("spark-gpu"), [state.series.gpu], ["var(--indigo)"], 100);
    } else {
      $("gpu-name").textContent = "Unavailable";
      $("gpu-util").textContent = "–";
      $("gpu-mem").textContent = "–";
      $("gpu-clock").textContent = "–";
      $("gpu-watts").textContent = "–";
    }

    // Disk
    const disk = s.disk;
    $("disk-rates").textContent = fmtRate(disk.readRate + disk.writeRate);
    $("disk-vol").textContent = disk.volumeName;
    $("disk-free-badge").textContent = fmtPercent(disk.usedPercent, 0) + " used";
    $("disk-used-bar").style.width = Math.max(0, Math.min(100, disk.usedPercent)).toFixed(1) + "%";
    $("disk-read").textContent = fmtRate(disk.readRate);
    $("disk-write").textContent = fmtRate(disk.writeRate);
    $("disk-free").textContent = fmtBytes(disk.free, false);
    $("disk-total").textContent = fmtBytes(disk.total, false);
    pushSeries(state.series.diskR, disk.readRate);
    pushSeries(state.series.diskW, disk.writeRate);
    renderSpark($("spark-disk"), [state.series.diskR, state.series.diskW], ["var(--teal)", "var(--amber)"], null);

    // Network
    const net = s.network;
    $("net-in").textContent = "↓ " + fmtRate(net.inRate);
    $("net-out").textContent = "↑ " + fmtRate(net.outRate);
    pushSeries(state.series.netIn, net.inRate);
    pushSeries(state.series.netOut, net.outRate);
    renderSpark($("spark-net"), [state.series.netIn, state.series.netOut], ["var(--accent)", "var(--green)"], null);
    if (net.wifi) {
      setBadge($("net-wifi-badge"), net.wifi.band || "Wi-Fi", "ok");
      $("net-ssid").textContent = net.wifi.ssid || "Connected";
      $("net-rssi").textContent = net.wifi.rssi != null ? net.wifi.rssi + " dBm" + (net.wifi.noise != null ? " / " + net.wifi.noise : "") : "–";
      $("net-rate").textContent = net.wifi.transmitRateMbps != null ? Math.round(net.wifi.transmitRateMbps) + " Mbps" : "–";
      $("net-channel").textContent = net.wifi.channel != null ? "Ch " + net.wifi.channel : "–";
    } else {
      setBadge($("net-wifi-badge"), "Wired / Other", "");
      $("net-ssid").textContent = "–";
      $("net-rssi").textContent = "–";
      $("net-rate").textContent = "–";
      $("net-channel").textContent = "–";
    }

    // Battery & Power
    const bat = s.battery;
    const pwr = s.power || {};
    const sysW = pwr.systemWatts != null ? pwr.systemWatts : ((pwr.cpuWatts || 0) + (pwr.gpuWatts || 0) + (pwr.aneWatts || 0) || null);
    if (bat) {
      $("power-card-label").textContent = "Battery & Power";
      $("pwr-k1").textContent = "System";
      $("pwr-k2").textContent = "Battery flow";
      $("pwr-k3").textContent = "Health";
      $("pwr-k4").textContent = "Cycles";
      $("bat-main").textContent = fmtPercent(bat.percent, 0);
      let stateText = "On Battery";
      let stateTone = bat.percent < 20 ? "crit" : (bat.percent < 35 ? "warn" : "");
      if (bat.isCharging) { stateText = "Charging"; stateTone = "ok"; }
      else if (bat.isFullyCharged) { stateText = "Full"; stateTone = "ok"; }
      else if (bat.isPluggedIn) { stateText = bat.hold || "Plugged In"; stateTone = bat.drainsWhilePluggedIn ? "warn" : "ok"; }
      setBadge($("bat-state"), stateText, stateTone);

      const subBits = [];
      if (bat.isCharging && bat.timeToFull) subBits.push("Full in " + fmtDuration(bat.timeToFull));
      else if (!bat.isPluggedIn && bat.timeRemaining) subBits.push(fmtDuration(bat.timeRemaining) + " left");
      if (bat.adapterWatts) subBits.push(bat.adapterWatts + "W adapter");
      $("bat-sub").textContent = subBits.join(" · ") || (bat.isPluggedIn ? "AC Power" : "Discharging");
      $("pwr-sys").textContent = fmtWatts(sysW);
      $("pwr-bat").textContent = (bat.batteryPower >= 0 ? "+" : "") + fmtWatts(bat.batteryPower);
      $("bat-health").textContent = bat.health != null ? fmtPercent(bat.health, 0) : "–";
      $("bat-cycles").textContent = bat.cycleCount + (bat.designCycleCount ? " / " + bat.designCycleCount : "");
      pushSeries(state.series.power, sysW != null ? sysW : Math.abs(bat.batteryPower));
    } else {
      $("power-card-label").textContent = "Power";
      $("pwr-k1").textContent = "System";
      $("pwr-k2").textContent = "CPU";
      $("pwr-k3").textContent = "GPU";
      $("pwr-k4").textContent = "Neural Engine";
      setBadge($("bat-state"), "AC Power", "ok");
      $("bat-main").textContent = fmtWatts(sysW);
      $("bat-sub").textContent = "Desktop / No Battery";
      $("pwr-sys").textContent = fmtWatts(sysW);
      $("pwr-bat").textContent = fmtWatts(pwr.cpuWatts);
      $("bat-health").textContent = fmtWatts(pwr.gpuWatts);
      $("bat-cycles").textContent = fmtWatts(pwr.aneWatts);
      pushSeries(state.series.power, sysW || 0);
    }
    renderSpark($("spark-power"), [state.series.power], ["var(--green)"], null);

    // Temperatures & Fans
    const sen = s.sensors;
    const thTone = sen.thermal === "critical" ? "crit" : ((sen.thermal === "serious" || sen.thermal === "fair") ? "warn" : "ok");
    const thLabel = { nominal: "Normal", fair: "Warm", serious: "Hot", critical: "Critical" }[sen.thermal] || sen.thermal;
    setBadge($("thermal-badge"), thLabel, thTone);
    $("temp-cpu").textContent = sen.cpuTemperature != null ? fmtTemp(sen.cpuTemperature) : "–";
    $("temp-gpu").textContent = sen.gpuTemperature != null ? "GPU " + fmtTemp(sen.gpuTemperature) : (sen.batteryTemperature != null ? "Bat " + fmtTemp(sen.batteryTemperature) : "No temp sensor");
    $("temp-bat").textContent = fmtTemp(sen.batteryTemperature);
    if (sen.fans && sen.fans.length) {
      $("fans-summary").textContent = sen.fans.map(f => Math.round(f.rpm) + " RPM").join(" · ");
    } else {
      $("fans-summary").textContent = "Passive / 0 RPM";
    }
    if (sen.cpuTemperature != null) {
      pushSeries(state.series.temp, sen.cpuTemperature);
      renderSpark($("spark-temp"), [state.series.temp], ["var(--amber)"], 110);
    }

    renderAppsTable();
  }

  function appSortValue(app, key) {
    if (key === "name") return app.name.toLowerCase();
    if (key === "disk") return (app.diskRead || 0) + (app.diskWrite || 0);
    if (key === "network") return (app.netIn || 0) + (app.netOut || 0);
    return app[key] || 0;
  }

  function renderAppsTable() {
    const body = $("apps-body");
    if (!state.latest) return;
    const q = state.filter.trim().toLowerCase();
    let list = (state.latest.apps || []).filter(app => {
      if (!state.showSystem && app.kind === "system") return false;
      if (q && !app.name.toLowerCase().includes(q) && !app.kind.toLowerCase().includes(q)) return false;
      return true;
    });
    const key = state.sortKey;
    const dir = state.sortAsc ? 1 : -1;
    list.sort((a, b) => {
      const va = appSortValue(a, key), vb = appSortValue(b, key);
      if (va < vb) return -1 * dir;
      if (va > vb) return 1 * dir;
      return 0;
    });
    $("apps-count").textContent = "(" + list.length + ")";
    while (body.firstChild) body.removeChild(body.firstChild);
    if (!list.length) {
      const tr = document.createElement("tr");
      const td = document.createElement("td");
      td.colSpan = 8;
      td.style.textAlign = "center";
      td.style.color = "var(--text-muted)";
      td.style.padding = "18px";
      td.textContent = "No matching apps";
      tr.appendChild(td);
      body.appendChild(tr);
      return;
    }
    for (const app of list.slice(0, 60)) {
      const tr = document.createElement("tr");

      const tdName = document.createElement("td");
      const nameWrap = document.createElement("div");
      nameWrap.className = "app-cell";
      const nm = document.createElement("span");
      nm.textContent = app.name;
      nameWrap.appendChild(nm);
      if (app.kind && app.kind !== "app") {
        const tag = document.createElement("span");
        tag.className = "kind-tag";
        tag.textContent = app.kind;
        nameWrap.appendChild(tag);
      }
      tdName.appendChild(nameWrap);
      tr.appendChild(tdName);

      const cells = [
        String(app.processes),
        fmtPercent(app.cpu, 1),
        fmtBytes(app.memory, true),
        app.gpu > 0.05 ? fmtPercent(app.gpu, 1) : "–",
        (app.diskRead + app.diskWrite) > 100 ? fmtRate(app.diskRead + app.diskWrite) : "–",
        (app.netIn + app.netOut) > 100 ? fmtRate(app.netIn + app.netOut) : "–",
        app.powerWatts > 0.01 ? fmtWatts(app.powerWatts) : "–"
      ];
      for (const text of cells) {
        const td = document.createElement("td");
        td.className = "num";
        td.textContent = text;
        tr.appendChild(td);
      }
      body.appendChild(tr);
    }
  }

  function historyValue(pt, metric) {
    switch (metric) {
      case "cpu": return pt.cpu || 0;
      case "memory": return pt.memory || 0;
      case "gpu": return pt.gpu || 0;
      case "disk": return (pt.diskRead || 0) + (pt.diskWrite || 0);
      case "network": return (pt.netIn || 0) + (pt.netOut || 0);
      case "power": return pt.power || 0;
      default: return pt.cpu || 0;
    }
  }

  function formatHistoryMetric(val, metric) {
    switch (metric) {
      case "cpu": case "gpu": return fmtPercent(val, 1);
      case "memory": return fmtBytes(val, true);
      case "disk": case "network": return fmtRate(val);
      case "power": return fmtWatts(val);
      default: return String(val);
    }
  }

  function renderHistory() {
    const section = $("history-section");
    const pts = state.historyPoints || [];
    if (!pts.length) {
      section.classList.add("hidden");
      return;
    }
    section.classList.remove("hidden");
    const metric = state.historyMetric;
    const vals = pts.map(p => historyValue(p, metric));
    const fixedMax = (metric === "cpu" || metric === "gpu") ? 100 : null;
    const maxVal = fixedMax || Math.max(...vals, 1) * 1.15;
    const avg = vals.reduce((a, b) => a + b, 0) / vals.length;
    const peak = Math.max(...vals);
    state.historySummary =
      "Average " + formatHistoryMetric(avg, metric) + " · Peak " + formatHistoryMetric(peak, metric) + " (" + pts.length + " points)";
    $("history-readout").textContent = state.historySummary;

    const svg = $("history-svg");
    while (svg.firstChild) svg.removeChild(svg.firstChild);
    const ns = "http://www.w3.org/2000/svg";
    const w = 900, h = 190, padTop = 10, padBottom = 10;

    // Subtle gridlines
    for (let g = 1; g <= 3; g++) {
      const y = padTop + ((h - padTop - padBottom) * g) / 4;
      const gl = document.createElementNS(ns, "line");
      gl.setAttribute("x1", "0"); gl.setAttribute("x2", String(w));
      gl.setAttribute("y1", y.toFixed(1)); gl.setAttribute("y2", y.toFixed(1));
      gl.setAttribute("stroke", "var(--border)");
      gl.setAttribute("stroke-width", "1");
      svg.appendChild(gl);
    }

    const colorMap = {
      cpu: "var(--accent)", memory: "var(--purple)", gpu: "var(--indigo)",
      disk: "var(--teal)", network: "var(--green)", power: "var(--amber)"
    };
    const color = colorMap[metric] || "var(--accent)";
    const n = Math.max(vals.length, 2);
    const coords = vals.map((v, i) => {
      const x = vals.length === 1 ? w : (i / (n - 1)) * w;
      const y = h - padBottom - (Math.max(0, Math.min(maxVal, v)) / maxVal) * (h - padTop - padBottom);
      return [x.toFixed(1), y.toFixed(1)];
    });

    const area = document.createElementNS(ns, "polygon");
    area.setAttribute("points", coords[0][0] + "," + (h - padBottom) + " " + coords.map(c => c.join(",")).join(" ") + " " + coords[coords.length - 1][0] + "," + (h - padBottom));
    area.setAttribute("fill", color);
    area.setAttribute("fill-opacity", "0.14");
    svg.appendChild(area);

    const poly = document.createElementNS(ns, "polyline");
    poly.setAttribute("points", coords.map(c => c.join(",")).join(" "));
    poly.setAttribute("fill", "none");
    poly.setAttribute("stroke", color);
    poly.setAttribute("stroke-width", "2.2");
    poly.setAttribute("stroke-linejoin", "round");
    svg.appendChild(poly);

    const fmtAxis = (d) => new Date(d).toLocaleString(undefined, state.historyRange === "7d"
      ? { month: "short", day: "numeric", hour: "2-digit", minute: "2-digit" }
      : { hour: "2-digit", minute: "2-digit" });
    $("history-start").textContent = fmtAxis(pts[0].date);
    $("history-mid").textContent = fmtAxis(pts[Math.floor(pts.length / 2)].date);
    $("history-end").textContent = fmtAxis(pts[pts.length - 1].date);
  }

  async function fetchSnapshot() {
    if (state.inFlight) return;
    state.inFlight = true;
    try {
      const res = await fetch("/api/snapshot", { headers: apiHeaders(), cache: "no-store" });
      if (res.status === 401) {
        setStatus("error", "Unauthorized");
        return;
      }
      if (!res.ok) throw new Error("HTTP " + res.status);
      const data = await res.json();
      renderSnapshot(data);
      if (!state.paused) setStatus("live", "Live · " + (refreshMs / 1000) + "s");
    } catch (_) {
      setStatus("error", "Reconnecting…");
    } finally {
      state.inFlight = false;
    }
  }

  async function fetchHistory() {
    try {
      const res = await fetch("/api/history?range=" + encodeURIComponent(state.historyRange), { headers: apiHeaders(), cache: "no-store" });
      if (!res.ok) return;
      const data = await res.json();
      state.historyPoints = Array.isArray(data.points) ? data.points : [];
      renderHistory();
    } catch (_) {
      // History is optional; keep dashboard clean if unavailable.
    }
  }

  function startTimers() {
    stopTimers();
    state.timer = setInterval(() => { if (!state.paused) fetchSnapshot(); }, refreshMs);
    state.historyTimer = setInterval(() => { if (!state.paused) fetchHistory(); }, 60000);
  }

  function stopTimers() {
    if (state.timer) clearInterval(state.timer);
    if (state.historyTimer) clearInterval(state.historyTimer);
    state.timer = null;
    state.historyTimer = null;
  }

  // Event bindings (no inline handlers for strict CSP)
  $("pause-btn").addEventListener("click", () => {
    state.paused = !state.paused;
    $("pause-btn").textContent = state.paused ? "Resume" : "Pause";
    $("pause-btn").classList.toggle("active", state.paused);
    if (state.paused) {
      setStatus("paused", "Paused");
    } else {
      setStatus("live", "Live · " + (refreshMs / 1000) + "s");
      fetchSnapshot();
    }
  });

  $("refresh-btn").addEventListener("click", () => {
    fetchSnapshot();
    fetchHistory();
  });

  $("app-search").addEventListener("input", (e) => {
    state.filter = e.target.value || "";
    renderAppsTable();
  });

  $("show-system").addEventListener("change", (e) => {
    state.showSystem = !!e.target.checked;
    renderAppsTable();
  });

  document.querySelectorAll("#apps-table th[data-sort]").forEach(th => {
    th.addEventListener("click", () => {
      const key = th.getAttribute("data-sort");
      if (state.sortKey === key) {
        state.sortAsc = !state.sortAsc;
      } else {
        state.sortKey = key;
        state.sortAsc = key === "name";
      }
      document.querySelectorAll("#apps-table th[data-sort]").forEach(el => {
        const base = el.textContent.replace(/\s*[↑↓]$/, "");
        if (el === th) {
          el.classList.add("sorted");
          el.textContent = base + (state.sortAsc ? " ↑" : " ↓");
        } else {
          el.classList.remove("sorted");
          el.textContent = base;
        }
      });
      renderAppsTable();
    });
  });

  document.querySelectorAll("#history-ranges button").forEach(btn => {
    btn.addEventListener("click", () => {
      state.historyRange = btn.getAttribute("data-range") || "24h";
      document.querySelectorAll("#history-ranges button").forEach(b => b.classList.toggle("active", b === btn));
      fetchHistory();
    });
  });

  document.querySelectorAll("#history-metrics button").forEach(btn => {
    btn.addEventListener("click", () => {
      state.historyMetric = btn.getAttribute("data-metric") || "cpu";
      document.querySelectorAll("#history-metrics button").forEach(b => b.classList.toggle("active", b === btn));
      renderHistory();
    });
  });

  $("history-svg").addEventListener("mousemove", (e) => {
    const pts = state.historyPoints;
    if (!pts || !pts.length) return;
    const rect = $("history-svg").getBoundingClientRect();
    if (rect.width <= 0) return;
    const frac = Math.max(0, Math.min(1, (e.clientX - rect.left) / rect.width));
    const idx = Math.min(pts.length - 1, Math.round(frac * (pts.length - 1)));
    const pt = pts[idx];
    const when = new Date(pt.date).toLocaleString(undefined, { month: "short", day: "numeric", hour: "2-digit", minute: "2-digit" });
    $("history-readout").textContent = when + " · " + formatHistoryMetric(historyValue(pt, state.historyMetric), state.historyMetric);
  });

  $("history-svg").addEventListener("mouseleave", () => {
    if (state.historySummary) $("history-readout").textContent = state.historySummary;
  });

  fetchSnapshot();
  fetchHistory();
  startTimers();
})();
"""#
}
