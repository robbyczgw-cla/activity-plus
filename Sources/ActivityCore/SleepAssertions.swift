import Darwin
import Foundation

/// A single active macOS power assertion from `pmset -g assertions`.
public struct SleepAssertion: Sendable, Identifiable, Hashable {
    public enum Category: String, Sendable, Hashable, CaseIterable {
        /// Prevents the display from sleeping (and therefore keeps the Mac awake).
        case displaySleep
        /// Prevents the system from entering sleep.
        case systemSleep
        /// Benign background or informational assertion (e.g. BackgroundTask, UserIsActive, ExternalMedia).
        case background

        /// Higher severity sorts first: displaySleep > systemSleep > background.
        public var severityRank: Int {
            switch self {
            case .displaySleep: 2
            case .systemSleep: 1
            case .background: 0
            }
        }
    }

    public let id: String
    public let pid: Int32
    public let processName: String
    /// Resolved owning app display name when available; otherwise `processName`.
    public let appName: String
    /// Raw pmset assertion type (e.g. `PreventUserIdleSystemSleep`, `NoDisplaySleepAssertion`).
    public let assertionType: String
    /// Human-provided assertion reason from `named: "..."`.
    public let assertionName: String
    public let durationSeconds: TimeInterval
    /// Optional auto-release timeout reported on the continuation line (`Timeout will fire in N secs`).
    public let timeoutSeconds: TimeInterval?
    public let category: Category

    public init(id: String, pid: Int32, processName: String, appName: String? = nil,
                assertionType: String, assertionName: String, durationSeconds: TimeInterval,
                timeoutSeconds: TimeInterval? = nil, category: Category? = nil) {
        self.id = id
        self.pid = pid
        self.processName = processName
        self.appName = appName ?? processName
        self.assertionType = assertionType
        self.assertionName = assertionName
        self.durationSeconds = durationSeconds
        self.timeoutSeconds = timeoutSeconds
        self.category = category ?? SleepAssertions.category(for: assertionType)
    }

    /// True when this assertion actively prevents display or system sleep.
    public var isBlocker: Bool { category != .background }

    /// Plain-English description of `assertionType`.
    public var plainType: String { SleepAssertions.plainType(for: assertionType) }
}

/// Assertions held by a single app or process, grouped for compact display.
public struct SleepAssertionGroup: Sendable, Identifiable, Hashable {
    public var id: String { appName }
    public let appName: String
    public let category: SleepAssertion.Category
    public let assertions: [SleepAssertion]

    public var longestDuration: TimeInterval {
        assertions.map(\.durationSeconds).max() ?? 0
    }
}

/// Snapshot of system-wide power assertion flags and per-process assertions at a moment in time.
public struct SleepAssertionsSnapshot: Sendable, Hashable {
    public let capturedAt: Date
    /// System-wide assertion flag counts from `Assertion status system-wide:` (e.g. `PreventUserIdleSystemSleep: 1`).
    public let flags: [String: Int]
    public let assertions: [SleepAssertion]

    public init(capturedAt: Date = Date(), flags: [String: Int] = [:], assertions: [SleepAssertion] = []) {
        self.capturedAt = capturedAt
        self.flags = flags
        self.assertions = assertions
    }

    /// Names of system-wide flags currently non-zero, sorted alphabetically.
    public var activeFlags: [String] {
        flags.filter { $0.value > 0 }.keys.sorted()
    }

    /// Active assertions that keep the display awake, longest held first.
    public var displaySleepBlockers: [SleepAssertion] {
        assertions.filter { $0.category == .displaySleep }.sorted(by: Self.sortOrder)
    }

    /// Active assertions that keep the system from sleeping, longest held first.
    public var systemSleepBlockers: [SleepAssertion] {
        assertions.filter { $0.category == .systemSleep }.sorted(by: Self.sortOrder)
    }

    /// All assertions preventing display or system sleep, display blockers first then longest held.
    public var sleepBlockers: [SleepAssertion] {
        assertions.filter(\.isBlocker).sorted(by: Self.sortOrder)
    }

    /// Non-blocking / benign background assertions, longest held first.
    public var backgroundAssertions: [SleepAssertion] {
        assertions.filter { !$0.isBlocker }.sorted(by: Self.sortOrder)
    }

    public var isPreventingDisplaySleep: Bool {
        !displaySleepBlockers.isEmpty
            || (flags["PreventUserIdleDisplaySleep"] ?? 0) > 0
    }

    public var isPreventingSystemSleep: Bool {
        !systemSleepBlockers.isEmpty
            || (flags["PreventSystemSleep"] ?? 0) > 0
            || (flags["PreventUserIdleSystemSleep"] ?? 0) > 0
            || (flags["PreventSystemSleepSecurityIndicator"] ?? 0) > 0
            || (flags["NetworkClientActive"] ?? 0) > 0
    }

    /// True when anything is preventing display or system sleep right now.
    public var isPreventingSleep: Bool {
        isPreventingDisplaySleep || isPreventingSystemSleep
    }

    /// Active sleep blockers grouped by owning app name, highest severity then longest held first.
    public var groupedBlockers: [SleepAssertionGroup] {
        Self.group(sleepBlockers)
    }

    /// Background assertions grouped by owning app name.
    public var groupedBackground: [SleepAssertionGroup] {
        Self.group(backgroundAssertions)
    }

    private static func group(_ items: [SleepAssertion]) -> [SleepAssertionGroup] {
        let grouped = Dictionary(grouping: items, by: \.appName)
        return grouped.map { appName, list in
            let sorted = list.sorted(by: sortOrder)
            let highest = sorted.map(\.category).max { $0.severityRank < $1.severityRank } ?? .background
            return SleepAssertionGroup(appName: appName, category: highest, assertions: sorted)
        }.sorted { lhs, rhs in
            if lhs.category.severityRank != rhs.category.severityRank {
                return lhs.category.severityRank > rhs.category.severityRank
            }
            if lhs.longestDuration != rhs.longestDuration {
                return lhs.longestDuration > rhs.longestDuration
            }
            return lhs.appName.localizedCaseInsensitiveCompare(rhs.appName) == .orderedAscending
        }
    }

    private static func sortOrder(_ lhs: SleepAssertion, _ rhs: SleepAssertion) -> Bool {
        if lhs.category.severityRank != rhs.category.severityRank {
            return lhs.category.severityRank > rhs.category.severityRank
        }
        if lhs.durationSeconds != rhs.durationSeconds {
            return lhs.durationSeconds > rhs.durationSeconds
        }
        if lhs.appName != rhs.appName {
            return lhs.appName.localizedCaseInsensitiveCompare(rhs.appName) == .orderedAscending
        }
        return lhs.pid < rhs.pid
    }

    /// JSON-friendly representation for `aplus --json` and MCP tools.
    public var details: [String: Any] {
        func serialize(_ item: SleepAssertion) -> [String: Any] {
            var dict: [String: Any] = [
                "pid": Int(item.pid),
                "process": item.processName,
                "app": item.appName,
                "type": item.assertionType,
                "plain_type": item.plainType,
                "category": item.category.rawValue,
                "name": item.assertionName,
                "duration_seconds": Int(item.durationSeconds.rounded()),
                "formatted_duration": Format.elapsed(item.durationSeconds),
            ]
            if let timeout = item.timeoutSeconds {
                dict["timeout_seconds"] = Int(timeout.rounded())
            }
            return dict
        }
        return [
            "captured_at": ISO8601DateFormatter().string(from: capturedAt),
            "preventing_sleep": isPreventingSleep,
            "preventing_display_sleep": isPreventingDisplaySleep,
            "preventing_system_sleep": isPreventingSystemSleep,
            "blocker_count": sleepBlockers.count,
            "flags": flags,
            "active_flags": activeFlags,
            "blockers": sleepBlockers.map(serialize),
            "background": backgroundAssertions.map(serialize),
        ]
    }
}

/// Live reader and pure parser for macOS power assertions (`pmset -g assertions`).
public enum SleepAssertions {
    private static let flagRegex = try! NSRegularExpression(pattern: #"^\s+([A-Za-z][A-Za-z0-9_]*)\s+(\d+)\s*$"#)
    private static let assertionRegex = try! NSRegularExpression(
        pattern: #"^\s*pid\s+(\d+)\((.+)\):\s+\[([^\]]+)\]\s+(\d+:\d{2}:\d{2})\s+([A-Za-z0-9_]+)(?:\s+named:\s+\"(.*)\")?\s*$"#
    )
    private static let timeoutRegex = try! NSRegularExpression(pattern: #"Timeout will fire in\s+(\d+)\s+secs"#)

    /// Reads live power assertions via `/usr/bin/pmset -g assertions` and resolves owning app names.
    public static func read() -> SleepAssertionsSnapshot {
        let result = ToolRunner.run("/usr/bin/pmset", ["-g", "assertions"], timeout: 5)
        guard result.succeeded else { return SleepAssertionsSnapshot() }
        let grouper = AppGrouper()
        var cache: [Int32: String?] = [:]
        return parse(result.output) { pid, processName in
            if let cached = cache[pid] { return cached }
            let resolved = resolveAppName(pid: pid, processName: processName, grouper: grouper)
            cache[pid] = resolved
            return resolved
        }
    }

    /// Pure parser for the output of `pmset -g assertions`.
    public static func parse(_ output: String, now: Date = Date(),
                             resolveApp: ((Int32, String) -> String?)? = nil) -> SleepAssertionsSnapshot {
        enum Section { case header, flags, owners, other }
        var section: Section = .header
        var flags: [String: Int] = [:]
        var assertions: [SleepAssertion] = []
        var seenIDs: [String: Int] = [:]

        for rawLine in output.components(separatedBy: .newlines) {
            let trimmed = rawLine.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("Assertion status system-wide:") {
                section = .flags
                continue
            }
            if trimmed.hasPrefix("Listed by owning process:") {
                section = .owners
                continue
            }
            if trimmed.hasPrefix("Kernel Assertions:") || trimmed.hasPrefix("PM ASL") || trimmed.hasPrefix("Idle sleep preventers:") {
                section = .other
                continue
            }

            switch section {
            case .flags:
                let ns = NSRange(rawLine.startIndex..., in: rawLine)
                if let match = flagRegex.firstMatch(in: rawLine, range: ns),
                   let nameRange = Range(match.range(at: 1), in: rawLine),
                   let valueRange = Range(match.range(at: 2), in: rawLine),
                   let value = Int(rawLine[valueRange])
                {
                    flags[String(rawLine[nameRange])] = value
                }
            case .owners:
                let ns = NSRange(rawLine.startIndex..., in: rawLine)
                if let match = assertionRegex.firstMatch(in: rawLine, range: ns),
                   let pidRange = Range(match.range(at: 1), in: rawLine),
                   let pid = Int32(rawLine[pidRange]),
                   let procRange = Range(match.range(at: 2), in: rawLine),
                   let tokenRange = Range(match.range(at: 3), in: rawLine),
                   let durRange = Range(match.range(at: 4), in: rawLine),
                   let typeRange = Range(match.range(at: 5), in: rawLine)
                {
                    let processName = String(rawLine[procRange])
                    let token = String(rawLine[tokenRange])
                    let duration = parseDuration(String(rawLine[durRange])) ?? 0
                    let type = String(rawLine[typeRange])
                    let name: String
                    if match.range(at: 6).location != NSNotFound, let nameRange = Range(match.range(at: 6), in: rawLine) {
                        name = String(rawLine[nameRange])
                    } else {
                        name = ""
                    }
                    let appName = resolveApp?(pid, processName) ?? processName
                    let baseID = "\(pid):\(token):\(type)"
                    let ordinal = seenIDs[baseID, default: 0]
                    seenIDs[baseID] = ordinal + 1
                    let id = ordinal == 0 ? baseID : "\(baseID)#\(ordinal)"
                    assertions.append(SleepAssertion(
                        id: id, pid: pid, processName: processName, appName: appName,
                        assertionType: type, assertionName: name, durationSeconds: duration,
                        timeoutSeconds: nil, category: category(for: type)
                    ))
                } else if !assertions.isEmpty,
                          let match = timeoutRegex.firstMatch(in: rawLine, range: ns),
                          let secsRange = Range(match.range(at: 1), in: rawLine),
                          let secs = TimeInterval(rawLine[secsRange])
                {
                    let last = assertions.removeLast()
                    assertions.append(SleepAssertion(
                        id: last.id, pid: last.pid, processName: last.processName, appName: last.appName,
                        assertionType: last.assertionType, assertionName: last.assertionName,
                        durationSeconds: last.durationSeconds, timeoutSeconds: secs, category: last.category
                    ))
                }
            case .header, .other:
                continue
            }
        }

        return SleepAssertionsSnapshot(capturedAt: now, flags: flags, assertions: assertions)
    }

    /// Parses `HH:MM:SS` durations (hours may exceed 99, e.g. `124:05:12`).
    public static func parseDuration(_ text: String) -> TimeInterval? {
        let parts = text.trimmingCharacters(in: .whitespaces).split(separator: ":")
        guard parts.count == 3,
              let hours = Double(parts[0]), hours >= 0,
              let minutes = Double(parts[1]), (0..<60).contains(minutes),
              let seconds = Double(parts[2]), (0..<60).contains(seconds)
        else { return nil }
        return hours * 3600 + minutes * 60 + seconds
    }

    /// Classifies a pmset assertion type into display-sleep blocker, system-sleep blocker, or benign background.
    public static func category(for assertionType: String) -> SleepAssertion.Category {
        switch assertionType {
        case "PreventUserIdleDisplaySleep", "NoDisplaySleepAssertion", "PreventDisplaySleep":
            return .displaySleep
        case "PreventSystemSleep", "PreventSystemSleepSecurityIndicator",
             "PreventUserIdleSystemSleep", "NoIdleSleepAssertion",
             "InternalPreventSleep", "SRPreventSleep", "NetworkClientActive":
            return .systemSleep
        default:
            let lower = assertionType.lowercased()
            if lower.contains("displaysleep") { return .displaySleep }
            if lower.contains("preventsleep") || lower.contains("idlesleep") || lower.contains("systemsleep") {
                return .systemSleep
            }
            return .background
        }
    }

    /// Plain-English description for UI, CLI, and MCP output.
    public static func plainType(for assertionType: String) -> String {
        switch assertionType {
        case "PreventUserIdleDisplaySleep", "NoDisplaySleepAssertion", "PreventDisplaySleep":
            return String(localized: "Keeps the display on")
        case "PreventSystemSleep", "PreventSystemSleepSecurityIndicator":
            return String(localized: "Blocks all sleep")
        case "PreventUserIdleSystemSleep", "NoIdleSleepAssertion", "InternalPreventSleep", "SRPreventSleep":
            return String(localized: "Prevents idle sleep")
        case "NetworkClientActive":
            return String(localized: "Remote client connected")
        case "ExternalMedia":
            return String(localized: "External drive mounted")
        case "BackgroundTask":
            return String(localized: "Background task")
        case "ApplePushServiceTask", "InteractivePushServiceTask":
            return String(localized: "Push notification service")
        case "SoftwareUpdateTask":
            return String(localized: "Software update")
        case "UserIsActive", "DeclareUserActivity":
            return String(localized: "Recent user activity")
        default:
            return assertionType
        }
    }

    private static func resolveAppName(pid: Int32, processName: String, grouper: AppGrouper) -> String? {
        if let responsible = Responsibility.responsiblePID(for: pid),
           let path = ProcessSampler.path(of: responsible),
           let bundle = grouper.bundle(forExecutable: path)
        {
            return bundle.name
        }
        if let path = ProcessSampler.path(of: pid),
           let bundle = grouper.bundle(forExecutable: path)
        {
            return bundle.name
        }
        return nil
    }
}
