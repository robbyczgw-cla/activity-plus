import CryptoKit
import Foundation
import Network
import Testing
@testable import ActivityCore

@Suite("Web dashboard")
struct WebDashboardTests {
    static func sampleSnapshot() -> SystemSnapshot {
        var s = SystemSnapshot()
        s.date = Date(timeIntervalSince1970: 1_750_000_000)
        s.interval = 2
        s.uptime = 93_600
        s.cpu.user = 18.4
        s.cpu.system = 6.2
        s.cpu.idle = 75.4
        s.cpu.perCore = [12, 16, 42, 38, 28, 32]
        s.cpu.clusters = [
            CoreCluster(name: "Efficiency", kind: .efficiency, cpus: 0..<2),
            CoreCluster(name: "Performance", kind: .performance, cpus: 2..<6),
        ]
        s.cpu.loadAverage = (2.15, 1.80, 1.45)

        s.memory.total = 32 << 30
        s.memory.app = 14 << 30
        s.memory.wired = 4 << 30
        s.memory.compressed = 2 << 30
        s.memory.cachedFiles = 6 << 30
        s.memory.swapUsed = 512 << 20
        s.memory.swapTotal = 2 << 30
        s.memory.swapOutRate = 128_000
        s.memory.pressure = .warning

        s.gpu = GPUStats()
        s.gpu?.name = "Integrated GPU"
        s.gpu?.utilization = 24.5
        s.gpu?.memoryInUse = 1_500_000_000

        s.disk.volumeName = "Macintosh HD"
        s.disk.total = 1_000_000_000_000
        s.disk.free = 350_000_000_000
        s.disk.readRate = 45_000_000
        s.disk.writeRate = 12_000_000
        s.disk.readSinceLaunch = 500_000_000
        s.disk.writtenSinceLaunch = 200_000_000

        s.network.inRate = 8_500_000
        s.network.outRate = 1_200_000
        s.network.receivedSinceLaunch = 900_000_000
        s.network.sentSinceLaunch = 150_000_000
        s.wifi = WiFiInfo(ssid: "OfficeNet", rssi: -54, noise: -91, channel: 36, band: "5 GHz", transmitRateMbps: 866)

        var bat = BatteryStats()
        bat.percent = 78
        bat.isCharging = true
        bat.isPluggedIn = true
        bat.timeToFull = 2700
        bat.batteryPower = 24.5
        bat.systemPower = 18.2
        bat.adapterInputPower = 45.0
        bat.adapterWatts = 67
        bat.cycleCount = 120
        bat.designCycleCount = 1000
        bat.health = 96.5
        bat.temperature = 31.4
        s.battery = bat

        s.chip.efficiencyMHz = 1800
        s.chip.performanceMHz = 3200
        s.chip.gpuMHz = 900
        s.chip.gpuMaxMHz = 1296
        s.chip.gpuWatts = 4.25

        s.sensors.cpuTemperature = 62.3
        s.sensors.gpuTemperature = 55.1
        s.sensors.batteryTemperature = 31.4
        s.sensors.fans = [SensorStats.Fan(name: "Left Fan", rpm: 1450, minRPM: 1200, maxRPM: 5800)]
        s.thermal = .fair

        var app1 = AppGroup(id: "app.browser", name: "Browser", kind: .app, bundlePath: nil, bundleID: nil, mainPID: 101, processes: [])
        app1.cpuPercent = 34.2
        app1.memory = 4 << 30
        app1.gpuPercent = 12.5
        app1.diskReadRate = 2_000_000
        app1.diskWriteRate = 500_000
        app1.netInRate = 4_000_000
        app1.netOutRate = 300_000
        app1.powerWatts = 3.4

        var app2 = AppGroup(id: "tool:compiler", name: "compiler", kind: .tool, bundlePath: nil, bundleID: nil, mainPID: 202, processes: [])
        app2.cpuPercent = 82.0
        app2.memory = 2 << 30
        app2.powerWatts = 6.1

        s.apps = [app1, app2]
        s.processCount = 412
        s.restrictedProcessCount = 24
        return s
    }

    static let sampleHost = WebDashboardHostInfo(
        name: "Test Mac",
        model: "MacBook Pro",
        chip: "Apple Silicon",
        osVersion: "Version 15.0"
    )

    static func sampleWebSnapshot() -> WebDashboardSnapshot {
        WebDashboardSnapshot(snapshot: sampleSnapshot(), host: sampleHost, version: "0.6.0")
    }

    static func assertSecurityHeaders(_ response: MiniHTTP.Response, isHTML: Bool) {
        #expect(response.headers["x-content-type-options"] == "nosniff")
        #expect(response.headers["cache-control"] == "no-store")
        #expect(response.headers["referrer-policy"] == "no-referrer")
        #expect(response.headers["x-frame-options"] == "DENY")
        let csp = response.headers["content-security-policy"] ?? ""
        #expect(csp.contains("default-src 'none'"))
        #expect(csp.contains("frame-ancestors 'none'"))
        if isHTML {
            #expect(csp.contains("script-src 'sha256-"))
            #expect(!csp.contains("script-src 'unsafe-inline'"))
            #expect(csp.contains("connect-src 'self'"))
        } else {
            #expect(csp == "default-src 'none'; frame-ancestors 'none'")
        }
    }

    @Test func snapshotJSONEncodesAllMetricsAndSanitizesNonFinite() throws {
        var raw = Self.sampleSnapshot()
        raw.cpu.user = .nan
        raw.network.inRate = .infinity
        let built = WebDashboardSnapshot(snapshot: raw, host: Self.sampleHost, version: "0.6.0")

        let data = try WebDashboard.encodeJSON(built)
        let decoded = try WebDashboard.decodeJSON(WebDashboardSnapshot.self, from: data)
        #expect(decoded == built)

        #expect(decoded.host.name == "Test Mac")
        #expect(decoded.uptime == 93_600)
        #expect(decoded.cpu.user == 0)
        #expect(decoded.cpu.cores == 6)
        #expect(decoded.cpu.clusters.count == 2)
        #expect(decoded.cpu.clusters[0].kind == "efficiency")
        #expect(decoded.cpu.clusters[0].usage == 14)
        #expect(decoded.cpu.clusters[0].clockMHz == 1800)
        #expect(decoded.cpu.clusters[1].kind == "performance")
        #expect(decoded.cpu.clusters[1].usage == 35)
        #expect(decoded.cpu.clusters[1].clockMHz == 3200)

        #expect(decoded.memory.pressure == "warning")
        #expect(decoded.memory.used == 20 << 30)
        #expect(decoded.memory.swapUsed == 512 << 20)

        #expect(decoded.gpu?.name == "Integrated GPU")
        #expect(decoded.gpu?.utilization == 24.5)
        #expect(decoded.gpu?.clockMHz == 900)
        #expect(decoded.gpu?.watts == 4.25)

        #expect(decoded.disk.used == 650_000_000_000)
        #expect(decoded.network.inRate == 0)
        #expect(decoded.network.wifi?.ssid == "OfficeNet")
        #expect(decoded.network.wifi?.rssi == -54)

        #expect(decoded.battery?.percent == 78)
        #expect(decoded.battery?.isCharging == true)
        #expect(decoded.battery?.systemPower == 18.2)
        #expect(decoded.sensors.cpuTemperature == 62.3)
        #expect(decoded.sensors.fans.first?.rpm == 1450)
        #expect(decoded.sensors.thermal == "fair")

        // Apps sorted by CPU descending.
        #expect(decoded.apps.map(\.name) == ["compiler", "Browser"])
        // Memory pressure warning generates at least one slowness hint.
        #expect(!decoded.alerts.isEmpty)
    }

    @Test func routingHealthSnapshotHistoryHTML404And405() throws {
        let snap = Self.sampleWebSnapshot()
        let historyPoint = HistoryStore.SystemPoint(
            date: Date(timeIntervalSince1970: 1_750_000_000),
            cpu: 22.5, memory: 12_000_000_000, gpu: 8.0,
            diskRead: 1000, diskWrite: 2000, netIn: 3000, netOut: 4000,
            battery: 80, power: 15.5
        )
        let responder = WebDashboardResponder(
            version: "0.6.0",
            refreshInterval: 2,
            snapshot: { snap },
            history: { _ in (true, [historyPoint]) }
        )

        // GET /
        let htmlRes = responder.respond(to: MiniHTTP.Request(method: "GET", path: "/"))
        #expect(htmlRes.status == 200)
        #expect(htmlRes.headers["content-type"] == "text/html; charset=utf-8")
        Self.assertSecurityHeaders(htmlRes, isHTML: true)
        let html = String(decoding: htmlRes.body, as: UTF8.self)
        #expect(html.contains("<!DOCTYPE html>"))
        #expect(html.contains("Activity+ Dashboard"))
        // Zero external asset URLs (allow only the standard W3C SVG XML namespace URI).
        let htmlWithoutSVGNS = html.replacingOccurrences(of: "http://www.w3.org/2000/svg", with: "")
        #expect(!htmlWithoutSVGNS.contains("https://"))
        #expect(!htmlWithoutSVGNS.contains("http://"))
        #expect(!html.contains("<script src="))
        #expect(!html.contains("rel=\"stylesheet\""))

        // Verify CSP script SHA-256 hash matches the actual <script> tag body.
        let scriptStart = try #require(html.range(of: "<script>"))
        let scriptEnd = try #require(html.range(of: "</script>", range: scriptStart.upperBound..<html.endIndex))
        let scriptBody = String(html[scriptStart.upperBound..<scriptEnd.lowerBound])
        let expectedHash = Data(SHA256.hash(data: Data(scriptBody.utf8))).base64EncodedString()
        #expect(htmlRes.headers["content-security-policy"]?.contains("script-src 'sha256-\(expectedHash)'") == true)

        // GET /api/health
        let healthRes = responder.respond(to: MiniHTTP.Request(method: "GET", path: "/api/health"))
        #expect(healthRes.status == 200)
        Self.assertSecurityHeaders(healthRes, isHTML: false)
        let health = try WebDashboard.decodeJSON(WebDashboardHealth.self, from: healthRes.body)
        #expect(health == WebDashboardHealth(status: "ok", version: "0.6.0"))

        // GET /api/snapshot
        let snapRes = responder.respond(to: MiniHTTP.Request(method: "GET", path: "/api/snapshot"))
        #expect(snapRes.status == 200)
        Self.assertSecurityHeaders(snapRes, isHTML: false)
        let decodedSnap = try WebDashboard.decodeJSON(WebDashboardSnapshot.self, from: snapRes.body)
        #expect(decodedSnap.host.name == "Test Mac")

        // GET /api/history with ranges
        for range in ["12h", "24h", "7d", "30d"] {
            let res = responder.respond(to: MiniHTTP.Request(method: "GET", path: "/api/history?range=\(range)"))
            #expect(res.status == 200)
            Self.assertSecurityHeaders(res, isHTML: false)
            let history = try WebDashboard.decodeJSON(WebDashboardHistoryResponse.self, from: res.body)
            #expect(history.range == range)
            #expect(history.available == true)
            #expect(history.points.count == 1)
            #expect(history.points[0].cpu == 22.5)
        }

        // Default range when omitted
        let defaultHist = responder.respond(to: MiniHTTP.Request(method: "GET", path: "/api/history"))
        #expect(defaultHist.status == 200)
        #expect(try WebDashboard.decodeJSON(WebDashboardHistoryResponse.self, from: defaultHist.body).range == "24h")

        // Invalid range -> 400
        let badRange = responder.respond(to: MiniHTTP.Request(method: "GET", path: "/api/history?range=99y"))
        #expect(badRange.status == 400)
        Self.assertSecurityHeaders(badRange, isHTML: false)

        // 404 unknown routes
        for path in ["/unknown", "/api/kill", "/api/delete", "/v1/summary"] {
            let res = responder.respond(to: MiniHTTP.Request(method: "GET", path: path))
            #expect(res.status == 404)
            Self.assertSecurityHeaders(res, isHTML: false)
        }

        // 405 non-GET on all known routes (strictly read-only)
        for method in ["POST", "PUT", "DELETE", "PATCH"] {
            for path in ["/", "/api/snapshot", "/api/history", "/api/health"] {
                let res = responder.respond(to: MiniHTTP.Request(method: method, path: path))
                #expect(res.status == 405)
                #expect(res.headers["allow"] == "GET")
                Self.assertSecurityHeaders(res, isHTML: false)
            }
        }

        // 503 when snapshot not yet available
        let emptyResponder = WebDashboardResponder(snapshot: { nil }, history: { _ in (false, []) })
        let unavailable = emptyResponder.respond(to: MiniHTTP.Request(method: "GET", path: "/api/snapshot"))
        #expect(unavailable.status == 503)
        Self.assertSecurityHeaders(unavailable, isHTML: false)
    }

    @Test func tokenAuthRequiresBearerOrQueryParameter() {
        let secret = "s3cr3t-dashboard-token"
        let responder = WebDashboardResponder(
            token: secret,
            version: "0.6.0",
            snapshot: { Self.sampleWebSnapshot() },
            history: { _ in (false, []) }
        )

        // Missing token -> 401 across all routes
        for path in ["/", "/api/snapshot", "/api/history", "/api/health"] {
            let res = responder.respond(to: MiniHTTP.Request(method: "GET", path: path))
            #expect(res.status == 401)
            #expect(res.headers["www-authenticate"] == "Bearer")
            Self.assertSecurityHeaders(res, isHTML: false)
        }

        // Wrong Bearer and wrong query token -> 401
        let wrongBearer = responder.respond(to: MiniHTTP.Request(method: "GET", path: "/api/snapshot", headers: ["Authorization": "Bearer wrong"]))
        #expect(wrongBearer.status == 401)
        let wrongQuery = responder.respond(to: MiniHTTP.Request(method: "GET", path: "/api/snapshot?token=wrong"))
        #expect(wrongQuery.status == 401)

        // Valid Bearer -> 200
        let okBearer = responder.respond(to: MiniHTTP.Request(method: "GET", path: "/api/snapshot", headers: ["Authorization": "Bearer \(secret)"]))
        #expect(okBearer.status == 200)

        // Valid ?token= -> 200 on root and history with additional query params
        let okRootQuery = responder.respond(to: MiniHTTP.Request(method: "GET", path: "/?token=\(secret)"))
        #expect(okRootQuery.status == 200)
        Self.assertSecurityHeaders(okRootQuery, isHTML: true)

        let okHistoryQuery = responder.respond(to: MiniHTTP.Request(method: "GET", path: "/api/history?range=12h&token=\(secret)"))
        #expect(okHistoryQuery.status == 200)
    }

    @Test func readOnlyHistoryReaderHandlesMissingAndPopulatedDatabase() throws {
        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("aplus-web-test-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        // Missing DB: gracefully returns empty and does NOT create file or directory.
        let missingURL = tmpDir.appendingPathComponent("nonexistent/history.sqlite")
        let missing = WebDashboardHistoryReader.read(from: missingURL, range: .hours24)
        #expect(missing.available == false)
        #expect(missing.points.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: missingURL.path))
        #expect(!FileManager.default.fileExists(atPath: tmpDir.path))

        // Populated HistoryStore DB: read-only reader sees the flushed rows.
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        let dbURL = tmpDir.appendingPathComponent("history.sqlite")
        let store = HistoryStore(url: dbURL)
        var s = Self.sampleSnapshot()
        s.date = Date()
        store.record(s)
        store.flush()

        let populated = WebDashboardHistoryReader.read(from: dbURL, range: .hours12)
        #expect(populated.available == true)
        #expect(!populated.points.isEmpty)
        #expect(populated.points[0].cpu > 20)
        #expect(populated.points[0].memory > 0)
    }

    @Test func loopbackHostDetection() {
        #expect(WebDashboard.isLoopbackHost("127.0.0.1") == true)
        #expect(WebDashboard.isLoopbackHost("127.0.1.5") == true)
        #expect(WebDashboard.isLoopbackHost("localhost") == true)
        #expect(WebDashboard.isLoopbackHost("LOCALHOST") == true)
        #expect(WebDashboard.isLoopbackHost("::1") == true)

        #expect(WebDashboard.isLoopbackHost("0.0.0.0") == false)
        #expect(WebDashboard.isLoopbackHost("::") == false)
        #expect(WebDashboard.isLoopbackHost("*") == false)
        #expect(WebDashboard.isLoopbackHost("192.0.2.10") == false)
        #expect(WebDashboard.isLoopbackHost("10.0.0.5") == false)
        #expect(WebDashboard.isLoopbackHost("") == false)
    }

    /// Real NWListener on 127.0.0.1 + real MiniHTTPClient over loopback.
    @Test func endToEndOverLoopback() async throws {
        let token = "loopback-e2e-token"
        let responder = WebDashboardResponder(
            token: token,
            version: "0.6.0",
            refreshInterval: 2,
            snapshot: { Self.sampleWebSnapshot() },
            history: { _ in (false, []) }
        )
        let server = MiniHTTPServer { request, reply in
            reply(responder.respond(to: request))
        }
        let port: UInt16 = try await withCheckedThrowingContinuation { continuation in
            let once = Once<Result<UInt16, Error>>()
            once.setHandler { continuation.resume(with: $0) }
            server.start(host: "127.0.0.1", port: 0) { state in
                switch state {
                case .listening(let port): once.fire(.success(port))
                case .failed(let reason): once.fire(.failure(MiniHTTPClient.Failure.unreachable(reason)))
                default: break
                }
            }
        }
        defer { server.stop() }
        let endpoint = NWEndpoint.hostPort(host: .ipv4(.loopback), port: NWEndpoint.Port(rawValue: port)!)

        // 401 without token
        let unauth = try await MiniHTTPClient.send(MiniHTTP.Request(method: "GET", path: "/api/snapshot"), to: endpoint, host: "127.0.0.1")
        #expect(unauth.status == 401)
        Self.assertSecurityHeaders(unauth, isHTML: false)

        // 200 HTML via ?token=
        let htmlRes = try await MiniHTTPClient.send(MiniHTTP.Request(method: "GET", path: "/?token=\(token)"), to: endpoint, host: "127.0.0.1")
        #expect(htmlRes.status == 200)
        Self.assertSecurityHeaders(htmlRes, isHTML: true)
        #expect(String(decoding: htmlRes.body, as: UTF8.self).contains("Activity+ Dashboard"))

        // 200 /api/snapshot via Bearer token
        let snapRes = try await MiniHTTPClient.send(
            MiniHTTP.Request(method: "GET", path: "/api/snapshot", headers: ["Authorization": "Bearer \(token)"]),
            to: endpoint,
            host: "127.0.0.1"
        )
        #expect(snapRes.status == 200)
        Self.assertSecurityHeaders(snapRes, isHTML: false)
        let snap = try WebDashboard.decodeJSON(WebDashboardSnapshot.self, from: snapRes.body)
        #expect(snap.cpu.cores == 6)
        #expect(snap.apps.count == 2)

        // 200 /api/health via Bearer token
        let healthRes = try await MiniHTTPClient.send(
            MiniHTTP.Request(method: "GET", path: "/api/health", headers: ["Authorization": "Bearer \(token)"]),
            to: endpoint,
            host: "127.0.0.1"
        )
        #expect(healthRes.status == 200)
        let health = try WebDashboard.decodeJSON(WebDashboardHealth.self, from: healthRes.body)
        #expect(health.status == "ok")

        // 200 /api/history?range=12h via query token
        let histRes = try await MiniHTTPClient.send(
            MiniHTTP.Request(method: "GET", path: "/api/history?range=12h&token=\(token)"),
            to: endpoint,
            host: "127.0.0.1"
        )
        #expect(histRes.status == 200)
        let hist = try WebDashboard.decodeJSON(WebDashboardHistoryResponse.self, from: histRes.body)
        #expect(hist.range == "12h")
        #expect(hist.available == false)
        #expect(hist.points.isEmpty)

        // 405 on POST
        let postRes = try await MiniHTTPClient.send(
            MiniHTTP.Request(method: "POST", path: "/api/snapshot", headers: ["Authorization": "Bearer \(token)"]),
            to: endpoint,
            host: "127.0.0.1"
        )
        #expect(postRes.status == 405)

        // 404 on unknown route
        let notFound = try await MiniHTTPClient.send(
            MiniHTTP.Request(method: "GET", path: "/does-not-exist", headers: ["Authorization": "Bearer \(token)"]),
            to: endpoint,
            host: "127.0.0.1"
        )
        #expect(notFound.status == 404)
    }
}
