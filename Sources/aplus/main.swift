import ActivityCore
import Foundation

// `aplus` — a terminal view of the same data the app shows.
//   aplus            top 15 apps by CPU after a 2 s measurement
//   aplus --memory   sort by memory
//   aplus --json     machine-readable output
//   aplus --processes the busiest processes with the command line the history keeps
//   aplus mcp        MCP server for AI agents (read-only tools)
//   aplus serve      local read-only web dashboard

let arguments = Set(CommandLine.arguments.dropFirst())
// `aplus mcp`: Model Context Protocol server on stdin/stdout for Claude, Codex & co.
if arguments.contains("mcp") { MCPServer.run() }
// `aplus serve`: optional read-only local web dashboard.
if CommandLine.arguments.dropFirst().first == "serve" {
    ServeCommand.run(arguments: Array(CommandLine.arguments.dropFirst(2)))
}
if arguments.contains("--usb") {
    let topology = USBTopology.read()
    let upsDevices = UPSSampler.sample()
    print(USBTopology.formatCLI(topology, includeInternal: arguments.contains("--all")))
    let upsText = UPSSampler.formatCLI(upsDevices)
    if !upsText.isEmpty {
        print("")
        print(upsText)
    }
    exit(0)
}
if arguments.contains("--net-usage") { NetworkUsageCLI.run(arguments: CommandLine.arguments); exit(0) }
let sampler = SystemSampler()
if arguments.contains("--speedtest") {
    // 1 GB sequential write + read on the startup disk, page cache bypassed.
    do {
        let result = try DiskBenchmark().run { _, _ in }
        print(String(format: "write %.0f MB/s   read %.0f MB/s   (%@)", result.writeMBps, result.readMBps, Format.storage(result.bytes)))
    } catch {
        print(error.localizedDescription)
    }
    exit(0)
}
if arguments.contains("--hardware") {
    // Probe of the newer hardware readers (IOReport power/frequency, network details).
    let chip = IOReportSampler()
    let topology = CoreTopology.current
    print("cores: " + topology.clusters.map { "\($0.name) (\($0.kind.rawValue)) CPUs \($0.cpus.lowerBound)-\($0.cpus.upperBound - 1)" }.joined(separator: ", ") + (topology.isClassic ? "" : "  [clocks and P-core share hidden]"))
    if arguments.contains("--verbose") { chip.channelDump().forEach { print($0) }; exit(0) }
    _ = chip.sample()
    for _ in 0..<3 {
        Thread.sleep(forTimeInterval: 1)
        let p = chip.sample()
        print("chip: cpu \(p.cpuWatts.map { String(format: "%.2f W", $0) } ?? "–")  gpu \(p.gpuWatts.map { String(format: "%.2f W", $0) } ?? "–")  ane \(p.aneWatts.map { String(format: "%.2f W", $0) } ?? "–")  E \(p.efficiencyMHz.map { String(format: "%.0f MHz", $0) } ?? "–")  P \(p.performanceMHz.map { String(format: "%.0f MHz", $0) } ?? "–")  GPU \(p.gpuMHz.map { String(format: "%.0f MHz", $0) } ?? "–")")
    }
    for i in NetworkInfo.interfaces() where i.isUp && !(i.ipv4.isEmpty && i.ipv6.isEmpty) {
        print("net: \(i.id) \(i.displayName) \(i.kind.rawValue)\(i.isPrimary ? " primary" : "") \(i.ipv4.joined(separator: ","))")
    }
    print("wifi:", NetworkInfo.wifi().map { "ssid \($0.ssid ?? "(no permission)") rssi \($0.rssi.map(String.init) ?? "–") channel \($0.channel.map(String.init) ?? "–") rate \($0.transmitRateMbps.map { String(format: "%.0f Mbps", $0) } ?? "–")" } ?? "none")
    let slowUSB = USBLinkCheck.slowStorage()
    print("usb drives below their speed:", slowUSB.isEmpty ? "none" : slowUSB.map { "\($0.name) (\($0.connected), supports \($0.supports))" }.joined(separator: ", "))
    let sensors = sampler.sensorList()
    for reading in sensors where reading.kind == .power && reading.value > 0.05 {
        print("power: \(reading.group) · \(reading.name) [\(reading.id)] \(String(format: "%.2f W", reading.value))")
    }
    print("gateway:", NetworkInfo.primaryGateway() ?? "–", " dns:", NetworkInfo.dnsServers().joined(separator: ", "))
    exit(0)
}
if arguments.contains("--bench") {
    for (name, ms) in sampler.benchmark() { print(name.padding(toLength: 20, withPad: " ", startingAt: 0), String(format: "%7.1f ms", ms)) }
    exit(0)
}
if arguments.contains("--assertions") {
    let assertions = SleepAssertions.read()
    if arguments.contains("--json") {
        let data = try JSONSerialization.data(withJSONObject: assertions.details, options: [.prettyPrinted, .sortedKeys])
        print(String(decoding: data, as: UTF8.self))
        exit(0)
    }
    if !assertions.activeFlags.isEmpty {
        print("Active flags: " + assertions.activeFlags.joined(separator: ", "))
    }
    if assertions.sleepBlockers.isEmpty {
        print("Nothing is keeping your Mac awake.")
    } else {
        print("Keeping your Mac awake (\(assertions.sleepBlockers.count)):")
        for a in assertions.sleepBlockers {
            let proc = a.appName == a.processName ? a.appName : "\(a.appName) (\(a.processName))"
            let reason = a.assertionName.isEmpty ? "" : " — \"\(a.assertionName)\""
            print("  [\(a.plainType)] \(proc) (pid \(a.pid)) for \(Format.elapsed(a.durationSeconds))\(reason)")
        }
    }
    if !assertions.backgroundAssertions.isEmpty {
        print("Background assertions (\(assertions.backgroundAssertions.count)):")
        for a in assertions.backgroundAssertions {
            print("  [\(a.plainType)] \(a.appName) (pid \(a.pid)) for \(Format.elapsed(a.durationSeconds))")
        }
    }
    exit(0)
}
if arguments.contains("--wakes") || arguments.contains("--stops") {
    // Sanity check of the background diagnosis readers: dark wakes per night (pmset log) and apps macOS stopped (unified log).
    if arguments.contains("--wakes") {
        let start = Date()
        let lines = SleepWakes.readLog() ?? []
        let parsed = SleepWakes.parse(lines: lines, since: Date().addingTimeInterval(-7 * 86_400))
        print(String(format: "pmset log: %d relevant lines, %d dark wakes in 7 days, read in %.1f s", lines.count, parsed.wakes.count, Date().timeIntervalSince(start)))
        for night in SleepWakes.nights(parsed.wakes, sleeps: parsed.sleeps).prefix(7) {
            let causes = Dictionary(grouping: night.wakes, by: \.cause).map { "\($0.key.rawValue) \($0.value.count)" }.sorted().joined(separator: ", ")
            print("\(night.evening.formatted(date: .abbreviated, time: .omitted)): \(night.wakes.count) wakes, \(Format.duration(night.asleep)) asleep — \(causes)")
        }
        let attributed = parsed.wakes.filter { $0.requester != nil }.count
        print("scheduled wakes with a requester: \(attributed), with assertion holders: \(parsed.wakes.filter { !$0.holders.isEmpty }.count)")
    }
    if arguments.contains("--stops") {
        let start = Date()
        let stops = AppStops.read(since: Date().addingTimeInterval(-86_400)) ?? []
        print(String(format: "unified log, 24 h: %d stops, read in %.1f s", stops.count, Date().timeIntervalSince(start)))
        for (phrase, list) in Dictionary(grouping: stops, by: \.reasonPhrase) { print("  \(list.count)× \(phrase)") }
    }
    exit(0)
}
if arguments.contains("--diskmap") {
    // `aplus --diskmap <folder>`: builds the Explore size map of a folder, prints timing, the biggest folders and kinds.
    let all = CommandLine.arguments
    let path = all.firstIndex(of: "--diskmap").flatMap { all.index(after: $0) < all.count ? all[all.index(after: $0)] : nil } ?? FileManager.default.currentDirectoryPath
    let start = Date()
    let index = DiskIndex.build(root: URL(fileURLWithPath: path, isDirectory: true))
    let built = Date().timeIntervalSince(start)
    let rootNode = index.node(index.rootID)!
    print(String(format: "%@: %@ in %d files, %d entries, built in %.2f s", path, Format.storage(rootNode.bytes), rootNode.fileCount, index.nodeCount, built))
    let cache = FileManager.default.temporaryDirectory.appendingPathComponent("aplus-diskmap-\(getpid()).bin")
    var mark = Date()
    try? index.save(to: cache)
    let saved = Date().timeIntervalSince(mark)
    mark = Date()
    let loaded = DiskIndex.load(from: cache)
    let size = (try? FileManager.default.attributesOfItem(atPath: cache.path)[.size] as? Int) ?? 0
    print(String(format: "cache %@: save %.3f s, load %.3f s (%@)", Format.storage(UInt64(size)), saved, Date().timeIntervalSince(mark), loaded == nil ? "FAILED" : "ok"))
    try? FileManager.default.removeItem(at: cache)
    for child in index.children(of: index.rootID).prefix(15) {
        print(Format.storage(child.bytes).padding(toLength: 10, withPad: " ", startingAt: 0), String(child.fileCount).padding(toLength: 8, withPad: " ", startingAt: 0), child.kind.rawValue.padding(toLength: 10, withPad: " ", startingAt: 0), child.name)
    }
    mark = Date()
    let kinds = index.kindTotals(under: index.rootID).sorted { $0.value > $1.value }
    print(String(format: "kinds (%.3f s):", Date().timeIntervalSince(mark)), kinds.map { "\($0.key.rawValue) \(Format.storage($0.value))" }.joined(separator: ", "))
    mark = Date()
    let biggest = index.files(matching: FileQuery(), limit: 5)
    print(String(format: "biggest files (%.3f s):", Date().timeIntervalSince(mark)), biggest.map { "\($0.name) \(Format.storage($0.bytes))" }.joined(separator: ", "))
    exit(0)
}
_ = sampler.sample()                 // First sample only primes the counters.
Thread.sleep(forTimeInterval: 2)
let snapshot = sampler.sample()

let sorted = snapshot.apps.sorted {
    arguments.contains("--memory") ? $0.memory > $1.memory : $0.cpuPercent > $1.cpuPercent
}

if arguments.contains("--processes") {
    // The busiest processes with the shortened, redacted command line the history stores.
    func weight(_ p: ProcessSample) -> Double { p.cpuPercent + Double(p.memory) / 1_000_000_000 }
    var pairs: [(String, ProcessSample)] = []
    for app in snapshot.apps { for p in app.processes { pairs.append((app.name, p)) } }
    let processes = pairs.sorted { weight($0.1) > weight($1.1) }.prefix(25)
    for (app, p) in processes {
        let command = p.hasDetails ? ProcessCommand.short(pid: p.pid, fallback: p.name) : p.name
        print(app.padding(toLength: 18, withPad: " ", startingAt: 0), String(format: "%6.1f%%", p.cpuPercent), String(p.pid).padding(toLength: 7, withPad: " ", startingAt: 0), command)
    }
    exit(0)
}

if arguments.contains("--json") {
    let apps = sorted.map { app -> [String: Any] in
        ["name": app.name, "kind": app.kind.rawValue, "processes": app.processes.count,
         "cpu": (app.cpuPercent * 10).rounded() / 10, "memory": app.memory,
         "gpu": (app.gpuPercent * 10).rounded() / 10, "power": (app.powerWatts * 100).rounded() / 100,
         "netIn": Int(app.netInRate), "netOut": Int(app.netOutRate),
         "diskRead": Int(app.diskReadRate), "diskWrite": Int(app.diskWriteRate),
         "neuralMemory": app.neuralMemory,
         "pCoreShare": app.pCoreShare.map { ($0 * 1000).rounded() / 1000 } as Any? ?? NSNull(),
         "ipc": app.ipc.map { ($0 * 100).rounded() / 100 } as Any? ?? NSNull()]
    }
    let round1 = { (v: Double?) -> Any in v.map { ($0 * 10).rounded() / 10 } ?? NSNull() }
    let round2 = { (v: Double) -> Double in (v * 100).rounded() / 100 }
    let fans = snapshot.sensors.fans.map { fan -> [String: Any] in
        ["name": fan.name, "rpm": Int(fan.rpm.rounded()),
         "minRpm": fan.minRPM.map { Int($0.rounded()) } as Any? ?? NSNull(),
         "maxRpm": fan.maxRPM.map { Int($0.rounded()) } as Any? ?? NSNull()]
    }
    let batteryLedger: Any = snapshot.battery.map { b in
        BatteryLedger.summarize(entries: HistoryStore().batteryLedgerEntries(), current: b,
                                manufactureDate: BatteryLedger.readManufactureDate()).details as Any
    } ?? NSNull()
    let payload: [String: Any] = [
        "cpu": ["user": snapshot.cpu.user, "system": snapshot.cpu.system, "cores": snapshot.cpu.perCore,
                "loadAverage": [round2(snapshot.cpu.loadAverage.0), round2(snapshot.cpu.loadAverage.1), round2(snapshot.cpu.loadAverage.2)]],
        "memory": ["total": snapshot.memory.total, "used": snapshot.memory.used, "app": snapshot.memory.app,
                   "wired": snapshot.memory.wired, "compressed": snapshot.memory.compressed,
                   "swapUsed": snapshot.memory.swapUsed, "pressure": snapshot.memory.pressure.label],
        "gpu": snapshot.gpu.map {
            ["name": $0.name, "utilization": ($0.utilization * 10).rounded() / 10, "memoryInUse": $0.memoryInUse] as [String: Any]
        } ?? NSNull(),
        "disk": ["volumeName": snapshot.disk.volumeName, "total": snapshot.disk.total, "free": snapshot.disk.free,
                 "readRate": Int(snapshot.disk.readRate), "writeRate": Int(snapshot.disk.writeRate)],
        "network": ["inRate": Int(snapshot.network.inRate), "outRate": Int(snapshot.network.outRate)],
        "sensors": ["cpuTemperature": round1(snapshot.sensors.cpuTemperature),
                    "gpuTemperature": round1(snapshot.sensors.gpuTemperature),
                    "batteryTemperature": round1(snapshot.sensors.batteryTemperature),
                    "fans": fans],
        "thermal": snapshot.thermal.rawValue,
        "uptime": Int(snapshot.uptime),
        "processes": snapshot.processCount, "restricted": snapshot.restrictedProcessCount,
        "apps": apps,
        "battery": snapshot.battery.map { $0.details as Any } ?? NSNull(),
        "battery_ledger": batteryLedger,
        "sleep_assertions": SleepAssertions.read().details,
    ]
    let data = try JSONSerialization.data(withJSONObject: payload, options: [.prettyPrinted, .sortedKeys])
    print(String(decoding: data, as: UTF8.self))
    exit(0)
}

let m = snapshot.memory
print("CPU \(Format.percent(snapshot.cpu.total)) (user \(Format.percent(snapshot.cpu.user)), system \(Format.percent(snapshot.cpu.system)))  ·  load \(String(format: "%.2f", snapshot.cpu.loadAverage.0))")
print("Memory \(Format.memory(m.used)) of \(Format.memory(m.total))  ·  app \(Format.memory(m.app)) wired \(Format.memory(m.wired)) compressed \(Format.memory(m.compressed))  ·  swap \(Format.memory(m.swapUsed))  ·  pressure \(m.pressure.label)")
print("Disk \(Format.storage(snapshot.disk.free)) free  ·  read \(Format.rate(snapshot.disk.readRate)) write \(Format.rate(snapshot.disk.writeRate))")
print("Network ↓ \(Format.rate(snapshot.network.inRate)) ↑ \(Format.rate(snapshot.network.outRate))")
if let gpu = snapshot.gpu { print("GPU \(gpu.name) \(Format.percent(gpu.utilization))  ·  \(Format.memory(gpu.memoryInUse))") }
if let b = snapshot.battery {
    print("Battery \(Format.percent(b.percent))\(b.isPluggedIn ? " plugged in" : "")  ·  health \(b.health.map { Format.percent($0) } ?? "–")  ·  cycles \(b.cycleCount)\(b.designCycleCount.map { "/\($0)" } ?? "")  ·  system \(b.systemPower.map(Format.watts) ?? "–")")
    if b.isCharging {
        print("Charging \(Format.watts(b.batteryPower))\(b.chargeRate.map { String(format: "  ·  %+.0f %%/h", $0) } ?? "")\(b.timeToFull.map { "  ·  full in " + Format.duration($0) } ?? "")\(b.adapterInputPower.map { "  ·  adapter " + Format.watts($0) } ?? "")\(b.adapterWatts.map { " of \($0) W" } ?? "")")
    } else if let hold = b.hold {
        print(hold.summary)
    }
}
print("\(snapshot.processCount) processes → \(snapshot.apps.count) apps  (\(snapshot.restrictedProcessCount) without details)  ·  grouping API \(SystemSampler.groupingAvailable ? "ok" : "missing")\n")

func pad(_ s: String, _ n: Int) -> String { s.count >= n ? String(s.prefix(n)) : s + String(repeating: " ", count: n - s.count) }
func lpad(_ s: String, _ n: Int) -> String { s.count >= n ? s : String(repeating: " ", count: n - s.count) + s }
print(pad("APP", 28) + lpad("PROCS", 6) + lpad("CPU", 8) + lpad("MEMORY", 11) + lpad("GPU", 7) + lpad("POWER", 8) + lpad("NET ↓", 11))
for app in sorted.prefix(15) {
    print(pad(app.name, 28) + lpad("\(app.processes.count)", 6) + lpad(Format.percent(app.cpuPercent, decimals: 1), 8)
          + lpad(Format.memory(app.memory), 11) + lpad(Format.percent(app.gpuPercent), 7)
          + lpad(Format.watts(app.powerWatts), 8) + lpad(Format.rate(app.netInRate), 11))
}
