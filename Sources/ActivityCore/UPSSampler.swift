import Foundation
import IOKit.ps

/// Status of one external USB/HID Uninterruptible Power Supply (UPS), kept strictly separate
/// from the MacBook's internal battery.
public struct UPSStatus: Sendable, Hashable, Identifiable {
    public enum PowerState: String, Sendable, Hashable {
        case acPower = "AC Power"
        case batteryPower = "Battery Power"
        case offLine = "Off Line"
        case unknown = "Unknown"
    }

    public let id: String
    public let name: String
    public let transport: String?
    public let powerState: PowerState
    /// Battery charge percentage (0…100).
    public let chargePercent: Double
    public let isCharging: Bool
    public let isCharged: Bool
    /// Estimated runtime remaining on battery in minutes (nil if unknown or invalid).
    public let timeToEmptyMinutes: Int?
    /// Estimated minutes until fully charged (nil if unknown or not charging).
    public let timeToFullMinutes: Int?
    /// Output load percentage (0…100) when exposed by the UPS HID descriptor.
    public let loadPercent: Double?
    /// Output power in watts when exposed by the UPS HID descriptor (or derived from voltage × current).
    public let outputWatts: Double?
    /// Reported voltage in volts when exposed.
    public let voltage: Double?
    /// Reported battery health string ("Good", "Fair", "Poor") when exposed.
    public let batteryHealth: String?

    public var isOnBattery: Bool { powerState == .batteryPower }

    public init(
        id: String,
        name: String,
        transport: String? = nil,
        powerState: PowerState,
        chargePercent: Double,
        isCharging: Bool = false,
        isCharged: Bool = false,
        timeToEmptyMinutes: Int? = nil,
        timeToFullMinutes: Int? = nil,
        loadPercent: Double? = nil,
        outputWatts: Double? = nil,
        voltage: Double? = nil,
        batteryHealth: String? = nil
    ) {
        self.id = id
        self.name = name
        self.transport = transport
        self.powerState = powerState
        self.chargePercent = chargePercent
        self.isCharging = isCharging
        self.isCharged = isCharged
        self.timeToEmptyMinutes = timeToEmptyMinutes
        self.timeToFullMinutes = timeToFullMinutes
        self.loadPercent = loadPercent
        self.outputWatts = outputWatts
        self.voltage = voltage
        self.batteryHealth = batteryHealth
    }
}

/// Reads external UPS power sources via `IOPSCopyPowerSourcesInfo` without ever mixing them
/// with the Mac's internal battery (`InternalBattery`).
public enum UPSSampler {
    /// Live read from IOKit Power Sources (< 1 ms).
    public static func sample() -> [UPSStatus] {
        guard let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef]
        else { return [] }
        let descriptions: [[String: Any]] = list.compactMap { source in
            IOPSGetPowerSourceDescription(blob, source)?.takeUnretainedValue() as? [String: Any]
        }
        return parse(descriptions: descriptions)
    }

    /// Pure parser for IOPS power-source dictionaries (100% unit-testable without physical UPS hardware).
    public static func parse(descriptions: [[String: Any]]) -> [UPSStatus] {
        var result: [UPSStatus] = []
        for (index, dict) in descriptions.enumerated() {
            // Strictly select external UPS sources; internal MacBook batteries ("InternalBattery") are ignored.
            guard let type = dict[kIOPSTypeKey] as? String, type == kIOPSUPSType else { continue }
            if let present = boolValue(dict[kIOPSIsPresentKey]), !present { continue }

            let rawName = (dict[kIOPSNameKey] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            let name = (rawName?.isEmpty == false) ? rawName! : "UPS"
            let sourceID = (dict[kIOPSPowerSourceIDKey] as? NSNumber)?.intValue
            let id = sourceID.map { "ups-\($0)" } ?? "ups-\(index)-\(name)"
            let transport = (dict[kIOPSTransportTypeKey] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)

            let powerState: UPSStatus.PowerState = {
                switch dict[kIOPSPowerSourceStateKey] as? String {
                case kIOPSACPowerValue: return .acPower
                case kIOPSBatteryPowerValue: return .batteryPower
                case kIOPSOffLineValue: return .offLine
                default: return .unknown
                }
            }()

            let current = doubleValue(dict[kIOPSCurrentCapacityKey]) ?? 0
            let maximum = doubleValue(dict[kIOPSMaxCapacityKey]) ?? 100
            let chargePercent = maximum > 0 ? min(100, max(0, current / maximum * 100)) : min(100, max(0, current))

            let isCharging = boolValue(dict[kIOPSIsChargingKey]) ?? false
            let isCharged = boolValue(dict[kIOPSIsChargedKey]) ?? false

            let rawEmpty = intValue(dict[kIOPSTimeToEmptyKey])
            let timeToEmpty: Int? = rawEmpty.flatMap { ($0 >= 0 && $0 < 65535) ? $0 : nil }

            let rawFull = intValue(dict[kIOPSTimeToFullChargeKey])
            let timeToFull: Int? = {
                guard isCharging, let mins = rawFull, mins > 0, mins < 65535 else { return nil }
                return mins
            }()

            let loadPercent = firstDouble(in: dict, keys: ["Load", "Percent Load", "UPS Load", "PercentLoad"])
                .map { min(100, max(0, $0)) }

            let voltage: Double? = doubleValue(dict[kIOPSVoltageKey]).flatMap { raw in
                guard raw > 0 else { return nil }
                // IOPSKeys documents Voltage in mV (e.g. 13600 mV -> 13.6 V, 120000 mV -> 120 V).
                // Some UPS HID drivers report volts directly (e.g. 12.6 V, 120 V, 230 V).
                return raw > 500 ? raw / 1000.0 : raw
            }

            let directWatts = firstDouble(in: dict, keys: ["Watts", "Output Power", "OutputWatts", "ActivePower", "Current Power"])
                .flatMap { $0 >= 0 ? $0 : nil }
            let outputWatts: Double? = {
                if let directWatts { return directWatts }
                if let v = voltage, let currentMA = doubleValue(dict[kIOPSCurrentKey]), currentMA != 0 {
                    return v * abs(currentMA) / 1000.0
                }
                return nil
            }()

            let health = (dict[kIOPSBatteryHealthKey] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)

            result.append(UPSStatus(
                id: id,
                name: name,
                transport: transport?.isEmpty == true ? nil : transport,
                powerState: powerState,
                chargePercent: chargePercent,
                isCharging: isCharging,
                isCharged: isCharged,
                timeToEmptyMinutes: timeToEmpty,
                timeToFullMinutes: timeToFull,
                loadPercent: loadPercent,
                outputWatts: outputWatts,
                voltage: voltage,
                batteryHealth: health?.isEmpty == true ? nil : health
            ))
        }
        return result
    }

    /// Concise CLI summary for `aplus --usb`.
    public static func formatCLI(_ devices: [UPSStatus]) -> String {
        guard !devices.isEmpty else { return "" }
        var lines = ["UPS"]
        for ups in devices {
            var parts: [String] = [
                ups.powerState.rawValue,
                Format.percent(ups.chargePercent),
            ]
            if ups.isCharging { parts.append("charging") }
            if let mins = ups.timeToEmptyMinutes { parts.append("\(Format.duration(TimeInterval(mins * 60))) runtime") }
            if let mins = ups.timeToFullMinutes { parts.append("full in \(Format.duration(TimeInterval(mins * 60)))") }
            if let load = ups.loadPercent { parts.append("load \(Format.percent(load))") }
            if let watts = ups.outputWatts { parts.append(Format.watts(watts)) }
            if let v = ups.voltage { parts.append(String(format: "%.1f V", locale: Format.locale, v)) }
            let transport = ups.transport.map { " (\($0))" } ?? ""
            lines.append("  \(ups.name)\(transport) — \(parts.joined(separator: " · "))")
        }
        return lines.joined(separator: "\n")
    }

    // MARK: - Helpers

    private static func doubleValue(_ value: Any?) -> Double? {
        if let num = value as? NSNumber { return num.doubleValue }
        if let str = value as? String { return Double(str.trimmingCharacters(in: .whitespaces)) }
        return nil
    }

    private static func intValue(_ value: Any?) -> Int? {
        if let num = value as? NSNumber { return num.intValue }
        if let str = value as? String { return Int(str.trimmingCharacters(in: .whitespaces)) }
        return nil
    }

    private static func boolValue(_ value: Any?) -> Bool? {
        if let b = value as? Bool { return b }
        if let num = value as? NSNumber { return num.boolValue }
        return nil
    }

    private static func firstDouble(in dict: [String: Any], keys: [String]) -> Double? {
        for key in keys {
            if let v = doubleValue(dict[key]) { return v }
        }
        return nil
    }
}
