import ActivityCore
import Darwin
import Foundation

/// CLI runner for `aplus serve` — optional, strictly read-only local web dashboard.
enum ServeCommand {
    struct Options: Equatable {
        var host: String = WebDashboard.defaultHost
        var port: UInt16 = WebDashboard.defaultPort
        var interval: TimeInterval = WebDashboard.defaultInterval
        var token: String? = nil
        var showHelp: Bool = false

        enum ParseError: LocalizedError, Equatable {
            case missingValue(String)
            case invalidPort(String)
            case invalidInterval(String)
            case emptyToken
            case unknownArgument(String)

            var errorDescription: String? {
                switch self {
                case .missingValue(let flag): "Missing value for \(flag)."
                case .invalidPort(let raw): "Invalid port '\(raw)'. Expected an integer from 0 to 65535."
                case .invalidInterval(let raw): "Invalid interval '\(raw)'. Expected a number between 0.5 and 60 seconds."
                case .emptyToken: "Token must not be empty."
                case .unknownArgument(let arg): "Unknown option '\(arg)'. Run 'aplus serve --help' for usage."
                }
            }
        }

        static func parse(_ arguments: [String]) throws -> Options {
            var options = Options()
            var index = 0
            while index < arguments.count {
                let raw = arguments[index]
                let flag: String
                let inlineValue: String?
                if raw.hasPrefix("--"), let eq = raw.firstIndex(of: "=") {
                    flag = String(raw[..<eq])
                    inlineValue = String(raw[raw.index(after: eq)...])
                } else {
                    flag = raw
                    inlineValue = nil
                }

                func nextValue() throws -> String {
                    if let inlineValue { return inlineValue }
                    index += 1
                    guard index < arguments.count else { throw ParseError.missingValue(flag) }
                    return arguments[index]
                }

                switch flag {
                case "-h", "--help":
                    options.showHelp = true
                case "--host":
                    let value = try nextValue().trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !value.isEmpty else { throw ParseError.missingValue(flag) }
                    options.host = value
                case "--port":
                    let rawPort = try nextValue()
                    guard let parsed = UInt16(rawPort) else { throw ParseError.invalidPort(rawPort) }
                    options.port = parsed
                case "--interval":
                    let rawInterval = try nextValue()
                    guard let parsed = Double(rawInterval), parsed.isFinite, parsed >= 0.5, parsed <= 60 else {
                        throw ParseError.invalidInterval(rawInterval)
                    }
                    options.interval = parsed
                case "--token":
                    let value = try nextValue()
                    guard !value.isEmpty else { throw ParseError.emptyToken }
                    options.token = value
                default:
                    throw ParseError.unknownArgument(raw)
                }
                index += 1
            }
            return options
        }
    }

    static let usage = """
    Usage: aplus serve [options]

    Run a strictly read-only local web dashboard for Activity+.

    Options:
      --host <address>     Bind address (default: 127.0.0.1; use 0.0.0.0 for all interfaces)
      --port <number>      Port to listen on (default: 8765; 0 picks a free port)
      --interval <seconds> Sampling & refresh interval in seconds, 0.5–60 (default: 2)
      --token <secret>     Require Bearer header or ?token=<secret> query auth
      -h, --help           Show this help message
    """

    private final class StateStore: @unchecked Sendable {
        private let lock = NSLock()
        private var latestSnapshot: WebDashboardSnapshot?

        func update(_ snapshot: WebDashboardSnapshot) {
            lock.lock()
            latestSnapshot = snapshot
            lock.unlock()
        }

        func current() -> WebDashboardSnapshot? {
            lock.lock()
            defer { lock.unlock() }
            return latestSnapshot
        }
    }

    private final class Runner: @unchecked Sendable {
        let options: Options
        let sampler = SystemSampler()
        let alertEngine = AlertEngine()
        let hostInfo = WebDashboardHostInfo.current()
        let store = StateStore()
        let samplerQueue = DispatchQueue(label: "at.hifiteam.activityplus.serve.sampler")
        let shutdownQueue = DispatchQueue(label: "at.hifiteam.activityplus.serve.shutdown")

        var recentCPU: [Double] = []
        var recentAppCPU: [String: [Double]] = [:]
        var recentAlerts: [AppAlert] = []
        var timer: DispatchSourceTimer?
        var server: MiniHTTPServer?
        var signalSources: [DispatchSourceSignal] = []
        var didStart = false
        var stopping = false

        init(options: Options) {
            self.options = options
        }

        func run() -> Never {
            if !WebDashboard.isLoopbackHost(options.host), options.token == nil {
                writeStderr("Warning: binding to \(options.host) without --token exposes live system metrics on the network without authentication.\n")
                writeStderr("         Consider passing --token <secret> or binding to 127.0.0.1.\n")
            }

            // Prime counters and capture an initial snapshot so /api/snapshot is ready immediately.
            samplerQueue.sync {
                _ = sampler.sample()
                tickLocked()
            }

            let responder = WebDashboardResponder(
                token: options.token,
                version: WebDashboard.version,
                refreshInterval: options.interval,
                snapshot: { [store] in store.current() },
                history: { range in WebDashboardHistoryReader.read(range: range) }
            )

            let httpServer = MiniHTTPServer { request, reply in
                reply(responder.respond(to: request))
            }
            self.server = httpServer

            installSignalHandlers()
            startSamplingTimer()

            let displayHost = options.host
            let hasToken = options.token != nil
            httpServer.start(host: options.host, port: options.port) { [weak self] state in
                guard let self else { return }
                switch state {
                case .listening(let actualPort):
                    self.shutdownQueue.async {
                        guard !self.didStart else { return }
                        self.didStart = true
                        let url = Self.displayURL(host: displayHost, port: actualPort)
                        print(url)
                        if displayHost == "0.0.0.0" || displayHost == "::" || displayHost == "*" {
                            print("Listening on all interfaces (\(displayHost):\(actualPort))")
                        }
                        if hasToken {
                            print("Authentication enabled (Authorization: Bearer <token> or ?token=<token>)")
                        }
                        print("Read-only Activity+ dashboard · refresh \(Self.formatInterval(self.options.interval)) · Press Ctrl+C to stop")
                        fflush(stdout)
                    }
                case .failed(let reason):
                    self.shutdownQueue.async {
                        guard !self.stopping else { return }
                        self.writeStderr("Error: failed to listen on \(displayHost):\(self.options.port): \(reason)\n")
                        self.cleanupAndExit(code: 1)
                    }
                default:
                    break
                }
            }

            dispatchMain()
        }

        private func startSamplingTimer() {
            let source = DispatchSource.makeTimerSource(queue: samplerQueue)
            let intervalNs = Int((options.interval * 1_000_000_000).rounded())
            source.schedule(deadline: .now() + .nanoseconds(intervalNs), repeating: .nanoseconds(intervalNs))
            source.setEventHandler { [weak self] in self?.tickLocked() }
            source.resume()
            timer = source
        }

        private func tickLocked() {
            let raw = sampler.sample()
            recentCPU.append(raw.cpu.total)
            if recentCPU.count > 60 { recentCPU.removeFirst(recentCPU.count - 60) }
            for app in raw.apps {
                recentAppCPU[app.id, default: []].append(app.cpuPercent)
                if recentAppCPU[app.id]!.count > 60 {
                    recentAppCPU[app.id]!.removeFirst(recentAppCPU[app.id]!.count - 60)
                }
            }
            let liveIDs = Set(raw.apps.map(\.id))
            recentAppCPU = recentAppCPU.filter { liveIDs.contains($0.key) }

            let fired = alertEngine.evaluate(raw)
            if !fired.isEmpty {
                recentAlerts.append(contentsOf: fired)
            }
            let cutoff = raw.date.addingTimeInterval(-15 * 60)
            recentAlerts.removeAll { $0.date < cutoff }

            let diagnosis = Diagnostician.diagnose(DiagnosisInput(
                snapshot: raw,
                recentCPU: recentCPU,
                recentAppCPU: recentAppCPU
            ))
            let payload = WebDashboardSnapshot(
                snapshot: raw,
                host: hostInfo,
                version: WebDashboard.version,
                diagnosis: diagnosis,
                activeAlerts: recentAlerts
            )
            store.update(payload)
        }

        private func installSignalHandlers() {
            for sig in [SIGINT, SIGTERM] {
                signal(sig, SIG_IGN)
                let source = DispatchSource.makeSignalSource(signal: sig, queue: shutdownQueue)
                source.setEventHandler { [weak self] in
                    guard let self, !self.stopping else { return }
                    self.writeStderr("\nShutting down Activity+ dashboard...\n")
                    self.cleanupAndExit(code: 0)
                }
                source.resume()
                signalSources.append(source)
            }
        }

        private func cleanupAndExit(code: Int32) -> Never {
            stopping = true
            timer?.cancel()
            timer = nil
            server?.stop()
            server = nil
            for source in signalSources { source.cancel() }
            signalSources.removeAll()
            fflush(stdout)
            fflush(stderr)
            exit(code)
        }

        private func writeStderr(_ text: String) {
            FileHandle.standardError.write(Data(text.utf8))
        }

        static func displayURL(host: String, port: UInt16) -> String {
            let trimmed = host.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty || trimmed == "0.0.0.0" || trimmed == "::" || trimmed == "*" {
                return "http://127.0.0.1:\(port)"
            }
            if trimmed.contains(":") {
                return "http://[\(trimmed)]:\(port)"
            }
            return "http://\(trimmed):\(port)"
        }

        static func formatInterval(_ seconds: TimeInterval) -> String {
            seconds.rounded() == seconds ? "\(Int(seconds))s" : String(format: "%.1fs", seconds)
        }
    }

    static func run(arguments: [String]) -> Never {
        do {
            let options = try Options.parse(arguments)
            if options.showHelp {
                print(usage)
                exit(0)
            }
            let runner = Runner(options: options)
            runner.run()
        } catch {
            FileHandle.standardError.write(Data("Error: \(error.localizedDescription)\n".utf8))
            exit(2)
        }
    }
}
