import Foundation
import IOKit

/// Live USB and Thunderbolt bus/hub/device topology for Apple Silicon and Intel Macs (macOS 15+).
///
/// Live reading uses IOKit's `IOUSB` plane for USB (~1 ms, exposes `bcdUSB` for bottleneck checks and
/// works across macOS 15–27 even where `SPUSBDataType` is empty) and `system_profiler SPThunderboltDataType -json`
/// (~80 ms, only on demand) for Thunderbolt/USB4 buses and connected docks/devices.
/// Both pipelines feed pure, unit-testable builders so tests never depend on attached hardware.
public enum USBTopology {
    public struct Node: Sendable, Hashable, Identifiable {
        public enum Kind: String, Sendable, Hashable {
            case bus
            case hub
            case device
        }

        public enum Transport: String, Sendable, Hashable {
            case usb
            case thunderbolt
        }

        public let id: String
        public let name: String
        public let vendor: String?
        public let kind: Kind
        public let transport: Transport
        /// Human-readable protocol description (e.g. "USB 3.1 / 10 Gbps", "Thunderbolt 4").
        public let protocolLabel: String
        /// Negotiated link speed in Mbps (e.g. 480, 5_000, 10_000, 20_000, 40_000, 80_000).
        public let linkSpeedMbps: Double?
        /// Maximum advertised protocol/capability when known (e.g. "USB 3.2"), used for bottleneck detection.
        public let capableProtocol: String?
        /// Negotiated bus current draw in mA when reported.
        public let currentDrawMA: Int?
        /// Available bus current budget in mA when reported.
        public let powerAvailableMA: Int?
        /// True when negotiated speed is below the device's advertised capability.
        public let isBottlenecked: Bool
        /// Plain-language explanation when `isBottlenecked` is true.
        public let bottleneckReason: String?
        /// True for internal Apple root/T2/HID/built-in components hidden by default.
        public let isInternal: Bool
        /// Bus location ID or receptacle number when available.
        public let locationID: String?
        public let vendorID: Int?
        public let productID: Int?
        public let children: [Node]

        public init(
            id: String,
            name: String,
            vendor: String? = nil,
            kind: Kind,
            transport: Transport,
            protocolLabel: String,
            linkSpeedMbps: Double? = nil,
            capableProtocol: String? = nil,
            currentDrawMA: Int? = nil,
            powerAvailableMA: Int? = nil,
            isBottlenecked: Bool = false,
            bottleneckReason: String? = nil,
            isInternal: Bool = false,
            locationID: String? = nil,
            vendorID: Int? = nil,
            productID: Int? = nil,
            children: [Node] = []
        ) {
            self.id = id
            self.name = name
            self.vendor = vendor
            self.kind = kind
            self.transport = transport
            self.protocolLabel = protocolLabel
            self.linkSpeedMbps = linkSpeedMbps
            self.capableProtocol = capableProtocol
            self.currentDrawMA = currentDrawMA
            self.powerAvailableMA = powerAvailableMA
            self.isBottlenecked = isBottlenecked
            self.bottleneckReason = bottleneckReason
            self.isInternal = isInternal
            self.locationID = locationID
            self.vendorID = vendorID
            self.productID = productID
            self.children = children
        }

        /// Number of non-bus devices/hubs in this subtree (including self if not a bus).
        public var deviceCount: Int {
            let own = kind == .bus ? 0 : 1
            return own + children.reduce(0) { $0 + $1.deviceCount }
        }

        /// True if this node or any descendant is bottlenecked.
        public var hasBottleneckInSubtree: Bool {
            isBottlenecked || children.contains(where: \.hasBottleneckInSubtree)
        }
    }

    public struct Snapshot: Sendable, Hashable {
        public let buses: [Node]
        public let capturedAt: Date

        public init(buses: [Node] = [], capturedAt: Date = Date()) {
            self.buses = buses
            self.capturedAt = capturedAt
        }

        public var usbBusCount: Int { buses.filter { $0.transport == .usb }.count }
        public var thunderboltBusCount: Int { buses.filter { $0.transport == .thunderbolt }.count }

        /// Returns the bus tree filtered for display.
        /// When `includeInternal` is false, internal Apple/T2/HID clutter and empty root buses are omitted.
        public func filtered(includeInternal: Bool) -> [Node] {
            if includeInternal { return buses }
            return buses.compactMap { Self.filterNode($0, isRootBus: true) }
        }

        /// Total external (or all, when `includeInternal` is true) hubs + devices across all buses.
        public func deviceCount(includeInternal: Bool) -> Int {
            filtered(includeInternal: includeInternal).reduce(0) { $0 + $1.deviceCount }
        }

        /// All bottlenecked nodes in the filtered tree.
        public func bottlenecks(includeInternal: Bool = false) -> [Node] {
            var found: [Node] = []
            func walk(_ nodes: [Node]) {
                for node in nodes {
                    if node.isBottlenecked { found.append(node) }
                    walk(node.children)
                }
            }
            walk(filtered(includeInternal: includeInternal))
            return found
        }

        private static func filterNode(_ node: Node, isRootBus: Bool) -> Node? {
            let keptChildren = node.children.compactMap { filterNode($0, isRootBus: false) }
            if isRootBus {
                guard !keptChildren.isEmpty else { return nil }
            } else if node.isInternal && keptChildren.isEmpty {
                return nil
            }
            return Node(
                id: node.id,
                name: node.name,
                vendor: node.vendor,
                kind: node.kind,
                transport: node.transport,
                protocolLabel: node.protocolLabel,
                linkSpeedMbps: node.linkSpeedMbps,
                capableProtocol: node.capableProtocol,
                currentDrawMA: node.currentDrawMA,
                powerAvailableMA: node.powerAvailableMA,
                isBottlenecked: node.isBottlenecked,
                bottleneckReason: node.bottleneckReason,
                isInternal: node.isInternal,
                locationID: node.locationID,
                vendorID: node.vendorID,
                productID: node.productID,
                children: keptChildren
            )
        }
    }

    // MARK: - Raw IOKit USB Input (pure testable seam)

    /// Plain value representation of an `IOUSB` plane node, separated from IOKit handles for testing.
    public struct RawUSBNode: Sendable, Hashable {
        public let registryID: UInt64
        public let className: String
        public let entryName: String
        public let productName: String?
        public let vendorName: String?
        public let vendorID: Int?
        public let productID: Int?
        public let bcdUSB: Int?
        public let deviceSpeed: Int?
        public let deviceClass: Int?
        public let locationID: UInt32?
        public let builtIn: Bool
        public let nonRemovable: Bool
        public let currentDrawMA: Int?
        public let powerAvailableMA: Int?
        public let controllerProtocolRevision: String?
        public let children: [RawUSBNode]

        public init(
            registryID: UInt64 = 0,
            className: String = "",
            entryName: String = "",
            productName: String? = nil,
            vendorName: String? = nil,
            vendorID: Int? = nil,
            productID: Int? = nil,
            bcdUSB: Int? = nil,
            deviceSpeed: Int? = nil,
            deviceClass: Int? = nil,
            locationID: UInt32? = nil,
            builtIn: Bool = false,
            nonRemovable: Bool = false,
            currentDrawMA: Int? = nil,
            powerAvailableMA: Int? = nil,
            controllerProtocolRevision: String? = nil,
            children: [RawUSBNode] = []
        ) {
            self.registryID = registryID
            self.className = className
            self.entryName = entryName
            self.productName = productName
            self.vendorName = vendorName
            self.vendorID = vendorID
            self.productID = productID
            self.bcdUSB = bcdUSB
            self.deviceSpeed = deviceSpeed
            self.deviceClass = deviceClass
            self.locationID = locationID
            self.builtIn = builtIn
            self.nonRemovable = nonRemovable
            self.currentDrawMA = currentDrawMA
            self.powerAvailableMA = powerAvailableMA
            self.controllerProtocolRevision = controllerProtocolRevision
            self.children = children
        }
    }

    // MARK: - Live Reading

    /// Reads the current USB and Thunderbolt topology. Call on demand or on appear, not in a tight loop.
    public static func read() -> Snapshot {
        let usbRaw = readIOKitUSBPlane()
        var usbBuses = buildUSBTree(from: usbRaw)

        let tbResult = ToolRunner.run("/usr/sbin/system_profiler", ["SPThunderboltDataType", "-json"], timeout: 5)
        var tbBuses: [Node] = []
        if tbResult.succeeded, let data = tbResult.output.data(using: .utf8) {
            tbBuses = parseThunderboltJSON(data)
        }

        // Fallback if IOKit IOUSB returned no controllers (e.g. restricted sandbox).
        if usbBuses.isEmpty {
            let usbResult = ToolRunner.run("/usr/sbin/system_profiler", ["SPUSBHostDataType", "SPUSBDataType", "-json"], timeout: 5)
            if usbResult.succeeded, let data = usbResult.output.data(using: .utf8) {
                usbBuses = parseUSBSystemProfilerJSON(data)
            }
        }

        let sortedTB = tbBuses.sorted { ($0.locationID ?? $0.name) < ($1.locationID ?? $1.name) }
        let sortedUSB = usbBuses.sorted { ($0.locationID ?? $0.name) < ($1.locationID ?? $1.name) }
        return Snapshot(buses: sortedTB + sortedUSB, capturedAt: Date())
    }

    // MARK: - Speed & Protocol Formatting

    /// Formats a negotiated link speed in Mbps into a concise string ("480 Mbps", "5 Gbps", "40 Gbps").
    public static func formatSpeed(mbps: Double) -> String {
        if mbps >= 1000 {
            let gbps = mbps / 1000
            if abs(gbps.rounded() - gbps) < 0.05 {
                return "\(Int(gbps.rounded())) Gbps"
            }
            return String(format: "%.1f Gbps", locale: Format.locale, gbps)
        }
        if abs(mbps.rounded() - mbps) < 0.05 {
            return "\(Int(mbps.rounded())) Mbps"
        }
        return String(format: "%.1f Mbps", locale: Format.locale, mbps)
    }

    /// Maps IOKit `Device Speed` (0..7) to protocol label and negotiated Mbps.
    public static func usbSpeedInfo(deviceSpeed: Int) -> (protocolLabel: String, mbps: Double) {
        switch deviceSpeed {
        case 0: return ("USB 1.0", 1.5)
        case 1: return ("USB 1.1", 12)
        case 2: return ("USB 2.0", 480)
        case 3: return ("USB 3.0 / 5 Gbps", 5_000)
        case 4: return ("USB 3.1 / 10 Gbps", 10_000)
        case 5: return ("USB 3.2 / 20 Gbps", 20_000)
        case 6: return ("USB4 / 40 Gbps", 40_000)
        case 7: return ("USB4 / 80 Gbps", 80_000)
        default: return ("USB", 0)
        }
    }

    /// Maps `UsbHostControllerProtocolRevision` ("2.0", "3.0", "3.1", "3.2", "4.0") to label and max Mbps.
    public static func usbControllerProtocol(revision: String?, className: String) -> (protocolLabel: String, mbps: Double?) {
        let rev = revision?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if rev.hasPrefix("4") || className.localizedCaseInsensitiveContains("USB4") {
            return ("USB4 / 40 Gbps", 40_000)
        }
        if rev.hasPrefix("3.2") {
            return ("USB 3.2 / 20 Gbps", 20_000)
        }
        if rev.hasPrefix("3.1") {
            return ("USB 3.1 / 10 Gbps", 10_000)
        }
        if rev.hasPrefix("3") || className.localizedCaseInsensitiveContains("XHCI") {
            return ("USB 3.0 / 5 Gbps", 5_000)
        }
        if rev.hasPrefix("2") || className.localizedCaseInsensitiveContains("EHCI") {
            return ("USB 2.0", 480)
        }
        return ("USB", nil)
    }

    /// Parses speed text from `system_profiler`, e.g. "Up to 40 Gb/s", "Up to 20 Gb/s x2", "Up to 480 Mb/s", "5 Gb/s".
    public static func parseSpeedMbps(_ raw: String?) -> Double? {
        guard let raw else { return nil }
        let lower = raw.lowercased()
        // Extract primary numeric value followed by gb/s, gbps, mb/s, mbps
        let pattern = #"(\d+(?:\.\d+)?)\s*(gb/s|gbps|gbit/s|mb/s|mbps|mbit/s)(?:\s*[x×]\s*(\d+))?"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: lower, range: NSRange(lower.startIndex..., in: lower)),
              let numRange = Range(match.range(at: 1), in: lower),
              let unitRange = Range(match.range(at: 2), in: lower),
              let number = Double(lower[numRange])
        else { return nil }
        let unit = String(lower[unitRange])
        var lanes = 1.0
        if match.range(at: 3).location != NSNotFound,
           let laneRange = Range(match.range(at: 3), in: lower),
           let parsedLanes = Double(lower[laneRange]), parsedLanes > 0 {
            lanes = parsedLanes
        }
        let baseMbps = unit.hasPrefix("g") ? number * 1000 : number
        return baseMbps * lanes
    }

    /// Formats a `bcdUSB` value (e.g. `0x0320` → `"USB 3.2"`).
    public static func describeBCD(_ bcdUSB: Int) -> String {
        let major = (bcdUSB >> 8) & 0xFF
        let minor = (bcdUSB >> 4) & 0xF
        return "USB \(major).\(minor)"
    }

    // MARK: - Internal Device Detection

    private static let internalAppleKeywords: [String] = [
        "apple t2",
        "t2 controller",
        "ibridge",
        "internal keyboard",
        "internal trackpad",
        "facetime",
        "touch bar",
        "ambient light",
        "bluetooth usb",
        "bluetooth host",
        "apple usb vhci",
        "virtual hub",
        "root hub",
        "headset",
    ]

    /// True when a USB device/hub is internal Mac hardware clutter that should be hidden by default.
    public static func isInternalUSBDevice(
        name: String,
        vendor: String?,
        vendorID: Int?,
        builtIn: Bool,
        nonRemovable: Bool
    ) -> Bool {
        if builtIn { return true }
        let isAppleVendor = vendorID == 0x05AC || (vendor?.localizedCaseInsensitiveContains("Apple") ?? false)
        let lowerName = name.lowercased()
        if nonRemovable && isAppleVendor { return true }
        if isAppleVendor || lowerName.contains("apple") || lowerName.contains("ibridge") {
            if internalAppleKeywords.contains(where: { lowerName.contains($0) }) {
                return true
            }
        }
        return false
    }

    // MARK: - Pure Builders

    /// Builds normalized `Node` bus trees from raw `IOUSB` plane snapshots.
    public static func buildUSBTree(from rawBuses: [RawUSBNode]) -> [Node] {
        rawBuses.enumerated().map { index, raw in
            buildUSBNode(raw, isBus: true, pathPrefix: "usb-\(index)")
        }
    }

    private static func buildUSBNode(_ raw: RawUSBNode, isBus: Bool, pathPrefix: String) -> Node {
        let locHex = raw.locationID.map { String(format: "0x%08x", $0) }
        let id = raw.registryID != 0 ? "usb-\(raw.registryID)" : (locHex.map { "\(pathPrefix)-\($0)" } ?? "\(pathPrefix)-\(raw.entryName)")

        let children = raw.children.enumerated().map { idx, child in
            buildUSBNode(child, isBus: false, pathPrefix: "\(id)-\(idx)")
        }

        if isBus {
            let proto = usbControllerProtocol(revision: raw.controllerProtocolRevision, className: raw.className)
            let busName = busDisplayName(revision: raw.controllerProtocolRevision, className: raw.className, fallback: raw.entryName)
            return Node(
                id: id,
                name: busName,
                vendor: raw.vendorName ?? (raw.className.hasPrefix("Apple") ? "Apple" : nil),
                kind: .bus,
                transport: .usb,
                protocolLabel: proto.protocolLabel,
                linkSpeedMbps: proto.mbps,
                powerAvailableMA: raw.powerAvailableMA,
                isInternal: true,
                locationID: locHex,
                children: children
            )
        }

        let isHub = raw.deviceClass == 9 || !children.isEmpty || (raw.productName ?? raw.entryName).localizedCaseInsensitiveContains("hub")
        let displayName = trimmed(raw.productName) ?? trimmed(raw.entryName) ?? "USB Device"
        let vendor = trimmed(raw.vendorName)

        let speedInfo: (protocolLabel: String, mbps: Double?) = {
            if let speed = raw.deviceSpeed {
                let info = usbSpeedInfo(deviceSpeed: speed)
                return (info.protocolLabel, info.mbps > 0 ? info.mbps : nil)
            }
            return ("USB", nil)
        }()

        let bottleneck: (flag: Bool, capable: String?, reason: String?) = {
            guard let bcd = raw.bcdUSB, let speed = raw.deviceSpeed else { return (false, nil, nil) }
            let cap = describeBCD(bcd)
            if USBLinkCheck.isSlow(bcdUSB: bcd, deviceSpeed: speed) {
                let speedText = speedInfo.mbps.map { formatSpeed(mbps: $0) } ?? speedInfo.protocolLabel
                return (true, cap, String(localized: "Running at \(speedText), supports \(cap)"))
            }
            return (false, cap, nil)
        }()

        let internalDevice = isInternalUSBDevice(
            name: displayName,
            vendor: vendor,
            vendorID: raw.vendorID,
            builtIn: raw.builtIn,
            nonRemovable: raw.nonRemovable
        )

        return Node(
            id: id,
            name: displayName,
            vendor: vendor,
            kind: isHub ? .hub : .device,
            transport: .usb,
            protocolLabel: speedInfo.protocolLabel,
            linkSpeedMbps: speedInfo.mbps,
            capableProtocol: bottleneck.capable,
            currentDrawMA: raw.currentDrawMA,
            powerAvailableMA: raw.powerAvailableMA,
            isBottlenecked: bottleneck.flag,
            bottleneckReason: bottleneck.reason,
            isInternal: internalDevice,
            locationID: locHex,
            vendorID: raw.vendorID,
            productID: raw.productID,
            children: children
        )
    }

    private static func busDisplayName(revision: String?, className: String, fallback: String) -> String {
        if let rev = trimmed(revision) {
            return "USB \(rev) Bus"
        }
        if className.localizedCaseInsensitiveContains("USB4") { return "USB4 Bus" }
        if className.localizedCaseInsensitiveContains("XHCI") { return "USB 3 Bus" }
        if className.localizedCaseInsensitiveContains("EHCI") { return "USB 2 Bus" }
        return trimmed(fallback) ?? "USB Bus"
    }

    // MARK: - system_profiler JSON Parsers (Thunderbolt + USB fallback)

    /// Parses `system_profiler SPThunderboltDataType -json` into Thunderbolt bus/device trees.
    public static func parseThunderboltJSON(_ data: Data) -> [Node] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let entries = root["SPThunderboltDataType"] as? [[String: Any]]
        else { return [] }
        return entries.enumerated().map { index, dict in
            parseThunderboltEntry(dict, isBus: true, pathPrefix: "tb-\(index)")
        }
    }

    private static func parseThunderboltEntry(_ dict: [String: Any], isBus: Bool, pathPrefix: String) -> Node {
        let rawName = trimmed(dict["_name"] as? String) ?? ""
        let deviceName = trimmed(dict["device_name_key"] as? String)
        let vendor = trimmed(dict["vendor_name_key"] as? String)
        let mode = trimmed(dict["mode_key"] as? String)
        let route = trimmed(dict["route_string_key"] as? String)

        // Extract receptacle info when present on buses or docks.
        let receptacles = dict.compactMap { key, value -> [String: Any]? in
            guard key.hasPrefix("receptacle_"), let sub = value as? [String: Any] else { return nil }
            return sub
        }
        let firstReceptacle = receptacles.first
        let receptacleID = trimmed(firstReceptacle?["receptacle_id_key"] as? String)
        let speedString = trimmed(dict["current_speed_key"] as? String)
            ?? trimmed(firstReceptacle?["current_speed_key"] as? String)
        let speedMbps = parseSpeedMbps(speedString)
        let maxSpeedString = trimmed(dict["max_speed_key"] as? String)
            ?? trimmed(dict["capable_speed_key"] as? String)
        let maxSpeedMbps = parseSpeedMbps(maxSpeedString)

        let rawItems = dict["_items"] as? [[String: Any]] ?? []
        let children = rawItems.enumerated().map { idx, child in
            parseThunderboltEntry(child, isBus: false, pathPrefix: "\(pathPrefix)-\(idx)")
        }

        let proto = thunderboltProtocolLabel(mode: mode, rawName: rawName, speedMbps: speedMbps)
        let id = "\(pathPrefix)-\(rawName.isEmpty ? (deviceName ?? "node") : rawName)"

        if isBus {
            let busTitle: String = {
                if let port = receptacleID {
                    return "\(proto) · Port \(port)"
                }
                if rawName.hasPrefix("thunderbolt") {
                    let suffix = rawName.split(separator: "_").last.map(String.init)
                    if let suffix, let num = Int(suffix) {
                        return "\(proto) · Bus \(num)"
                    }
                }
                return deviceName ?? proto
            }()
            return Node(
                id: id,
                name: busTitle,
                vendor: vendor,
                kind: .bus,
                transport: .thunderbolt,
                protocolLabel: proto,
                linkSpeedMbps: speedMbps,
                isInternal: true,
                locationID: receptacleID.map { "port-\($0)" } ?? route,
                children: children
            )
        }

        let name = deviceName ?? (rawName.isEmpty ? "Thunderbolt Device" : rawName)
        let isHub = !children.isEmpty || name.localizedCaseInsensitiveContains("dock") || name.localizedCaseInsensitiveContains("hub")
        let isBottlenecked: Bool
        let bottleneckReason: String?
        let capableProto: String?
        if let current = speedMbps, let cap = maxSpeedMbps, cap > current * 1.1 {
            isBottlenecked = true
            capableProto = formatSpeed(mbps: cap)
            bottleneckReason = String(localized: "Running at \(formatSpeed(mbps: current)), supports \(formatSpeed(mbps: cap))")
        } else {
            isBottlenecked = false
            capableProto = nil
            bottleneckReason = nil
        }

        return Node(
            id: id,
            name: name,
            vendor: vendor,
            kind: isHub ? .hub : .device,
            transport: .thunderbolt,
            protocolLabel: proto,
            linkSpeedMbps: speedMbps,
            capableProtocol: capableProto,
            isBottlenecked: isBottlenecked,
            bottleneckReason: bottleneckReason,
            isInternal: false,
            locationID: route ?? receptacleID.map { "port-\($0)" },
            children: children
        )
    }

    static func thunderboltProtocolLabel(mode: String?, rawName: String, speedMbps: Double?) -> String {
        if let mode = trimmed(mode) {
            if mode.localizedCaseInsensitiveContains("usb4") {
                if let speedMbps, speedMbps >= 80_000 { return "USB4 / 80 Gbps" }
                return "USB4 / 40 Gbps"
            }
            return mode
        }
        let lower = rawName.lowercased()
        if lower.contains("thunderbolt5") || (speedMbps ?? 0) >= 80_000 { return "Thunderbolt 5" }
        if lower.contains("thunderboltusb4") { return "Thunderbolt / USB4" }
        if lower.contains("thunderbolt4") { return "Thunderbolt 4" }
        if lower.contains("thunderbolt3") { return "Thunderbolt 3" }
        if let speedMbps {
            if speedMbps >= 40_000 { return "Thunderbolt / USB4" }
            if speedMbps >= 20_000 { return "Thunderbolt 2" }
        }
        return "Thunderbolt"
    }

    /// Parses `system_profiler SPUSBHostDataType SPUSBDataType -json` (fallback & unit-testable parser).
    public static func parseUSBSystemProfilerJSON(_ data: Data) -> [Node] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return [] }
        let hostEntries = root["SPUSBHostDataType"] as? [[String: Any]] ?? []
        let legacyEntries = root["SPUSBDataType"] as? [[String: Any]] ?? []
        let entries = !hostEntries.isEmpty ? hostEntries : legacyEntries
        return entries.enumerated().map { index, dict in
            parseUSBProfilerEntry(dict, isBus: true, pathPrefix: "spusb-\(index)")
        }
    }

    private static func parseUSBProfilerEntry(_ dict: [String: Any], isBus: Bool, pathPrefix: String) -> Node {
        let name = trimmed(dict["_name"] as? String) ?? (isBus ? "USB Bus" : "USB Device")
        let vendor = trimmed(dict["manufacturer"] as? String) ?? trimmed(dict["USBKeyVendorName"] as? String)
        let location = trimmed(dict["location_id"] as? String) ?? trimmed(dict["USBKeyLocationID"] as? String)
        let driver = trimmed(dict["Driver"] as? String) ?? trimmed(dict["host_controller"] as? String) ?? ""
        let speedRaw = trimmed(dict["device_speed"] as? String) ?? trimmed(dict["USBKeySpeed"] as? String)
        let speedMbps = parseSpeedMbps(speedRaw)

        let rawItems = dict["_items"] as? [[String: Any]] ?? []
        let children = rawItems.enumerated().map { idx, child in
            parseUSBProfilerEntry(child, isBus: false, pathPrefix: "\(pathPrefix)-\(idx)")
        }

        let id = "\(pathPrefix)-\(location ?? name)"
        let powerAvailable = parseMilliamps(dict["bus_power"] ?? dict["USBKeyBusPowerAvailable"])
        let powerUsed = parseMilliamps(dict["bus_power_used"] ?? dict["USBKeyBusPowerUsed"])
        let extraCurrent = parseMilliamps(dict["extra_current_used"])
        let totalDraw: Int? = {
            switch (powerUsed, extraCurrent) {
            case let (u?, e?): return u + e
            case let (u?, nil): return u
            case let (nil, e?): return e
            case (nil, nil): return nil
            }
        }()

        let proto: String = {
            if isBus {
                if name.contains("3.2") { return "USB 3.2 / 20 Gbps" }
                if name.contains("3.1") { return "USB 3.1 / 10 Gbps" }
                if name.contains("3.0") { return "USB 3.0 / 5 Gbps" }
                if name.contains("4") { return "USB4 / 40 Gbps" }
                if name.contains("2.0") { return "USB 2.0" }
                return usbControllerProtocol(revision: nil, className: driver).protocolLabel
            }
            guard let mbps = speedMbps else { return "USB" }
            if mbps >= 40_000 { return "USB4 / 40 Gbps" }
            if mbps >= 20_000 { return "USB 3.2 / 20 Gbps" }
            if mbps >= 10_000 { return "USB 3.1 / 10 Gbps" }
            if mbps >= 5_000 { return "USB 3.0 / 5 Gbps" }
            if mbps >= 480 { return "USB 2.0" }
            if mbps >= 12 { return "USB 1.1" }
            return "USB 1.0"
        }()

        if isBus {
            return Node(
                id: id,
                name: name,
                vendor: vendor ?? (driver.hasPrefix("Apple") ? "Apple" : nil),
                kind: .bus,
                transport: .usb,
                protocolLabel: proto,
                linkSpeedMbps: speedMbps ?? usbControllerProtocol(revision: nil, className: driver).mbps,
                powerAvailableMA: powerAvailable,
                isInternal: true,
                locationID: location,
                children: children
            )
        }

        let builtIn = (dict["Built-in_Device"] as? String)?.lowercased() == "yes"
            || (dict["USBKeyHardwareType"] as? String)?.lowercased() == "built-in"
        let vendorID = parseHexInt(dict["vendor_id"] as? String)
        let productID = parseHexInt(dict["product_id"] as? String)
        let isHub = !children.isEmpty || name.localizedCaseInsensitiveContains("hub")
        let internalDevice = isInternalUSBDevice(name: name, vendor: vendor, vendorID: vendorID, builtIn: builtIn, nonRemovable: false)

        return Node(
            id: id,
            name: name,
            vendor: vendor,
            kind: isHub ? .hub : .device,
            transport: .usb,
            protocolLabel: proto,
            linkSpeedMbps: speedMbps,
            currentDrawMA: totalDraw,
            powerAvailableMA: powerAvailable,
            isInternal: internalDevice,
            locationID: location,
            vendorID: vendorID,
            productID: productID,
            children: children
        )
    }

    // MARK: - IOKit IOUSB Plane Walker

    private static func readIOKitUSBPlane() -> [RawUSBNode] {
        let root = IORegistryGetRootEntry(kIOMainPortDefault)
        guard root != 0 else { return [] }
        defer { IOObjectRelease(root) }

        var iterator: io_iterator_t = 0
        guard IORegistryEntryGetChildIterator(root, "IOUSB", &iterator) == KERN_SUCCESS else { return [] }
        defer { IOObjectRelease(iterator) }

        var buses: [RawUSBNode] = []
        var entry = IOIteratorNext(iterator)
        while entry != 0 {
            buses.append(readIOUSBEntry(entry))
            IOObjectRelease(entry)
            entry = IOIteratorNext(iterator)
        }
        return buses
    }

    private static func readIOUSBEntry(_ entry: io_registry_entry_t) -> RawUSBNode {
        var registryID: UInt64 = 0
        _ = IORegistryEntryGetRegistryEntryID(entry, &registryID)

        let className = (IOObjectCopyClass(entry)?.takeRetainedValue() as String?) ?? ""
        var nameBuffer = [CChar](repeating: 0, count: 128)
        let entryName = IORegistryEntryGetName(entry, &nameBuffer) == KERN_SUCCESS ? String(cString: nameBuffer) : className

        let productName = (IOKitProperty(entry, "USB Product Name") as? String)
            ?? (IOKitProperty(entry, "kUSBProductString") as? String)
        let vendorName = (IOKitProperty(entry, "USB Vendor Name") as? String)
            ?? (IOKitProperty(entry, "kUSBVendorString") as? String)
        let vendorID = (IOKitProperty(entry, "idVendor") as? NSNumber)?.intValue
        let productID = (IOKitProperty(entry, "idProduct") as? NSNumber)?.intValue
        let bcdUSB = (IOKitProperty(entry, "bcdUSB") as? NSNumber)?.intValue
        let deviceSpeed = (IOKitProperty(entry, "Device Speed") as? NSNumber)?.intValue
        let deviceClass = (IOKitProperty(entry, "bDeviceClass") as? NSNumber)?.intValue
        let locationID = (IOKitProperty(entry, "locationID") as? NSNumber)?.uint32Value
        let builtIn = (IOKitProperty(entry, "Built-In") as? Bool)
            ?? ((IOKitProperty(entry, "Built-In") as? NSNumber)?.boolValue ?? false)
        let nonRemovable: Bool = {
            if let str = IOKitProperty(entry, "non-removable") as? String { return str.lowercased() == "yes" }
            if let num = IOKitProperty(entry, "non-removable") as? NSNumber { return num.boolValue }
            return false
        }()
        let protocolRev = IOKitProperty(entry, "UsbHostControllerProtocolRevision") as? String

        // Current draw / available bus power (mA).
        let currentDraw = (IOKitProperty(entry, "kUSBCurrentAllocated") as? NSNumber)?.intValue
            ?? (IOKitProperty(entry, "RequestedPower") as? NSNumber)?.intValue
            ?? (IOKitProperty(entry, "Current Required") as? NSNumber)?.intValue
        let powerAvailable = (IOKitProperty(entry, "Bus Power Available") as? NSNumber)?.intValue
            ?? (IOKitProperty(entry, "kUSBWakePortCurrentLimit") as? NSNumber)?.intValue
            ?? (IOKitProperty(entry, "PortMaxPower") as? NSNumber)?.intValue

        var children: [RawUSBNode] = []
        var childIter: io_iterator_t = 0
        if IORegistryEntryGetChildIterator(entry, "IOUSB", &childIter) == KERN_SUCCESS {
            defer { IOObjectRelease(childIter) }
            var child = IOIteratorNext(childIter)
            while child != 0 {
                children.append(readIOUSBEntry(child))
                IOObjectRelease(child)
                child = IOIteratorNext(childIter)
            }
        }

        return RawUSBNode(
            registryID: registryID,
            className: className,
            entryName: entryName,
            productName: productName,
            vendorName: vendorName,
            vendorID: vendorID,
            productID: productID,
            bcdUSB: bcdUSB,
            deviceSpeed: deviceSpeed,
            deviceClass: deviceClass,
            locationID: locationID,
            builtIn: builtIn,
            nonRemovable: nonRemovable,
            currentDrawMA: currentDraw.flatMap { $0 > 0 ? $0 : nil },
            powerAvailableMA: powerAvailable.flatMap { $0 > 0 ? $0 : nil },
            controllerProtocolRevision: protocolRev,
            children: children
        )
    }

    // MARK: - CLI Text Formatting

    /// Formats the topology tree for `aplus --usb`.
    public static func formatCLI(_ snapshot: Snapshot, includeInternal: Bool = false) -> String {
        let nodes = snapshot.filtered(includeInternal: includeInternal)
        var lines = ["USB & Thunderbolt"]
        if nodes.isEmpty {
            let summary = busSummary(snapshot)
            lines.append("  No external devices connected (\(summary); pass --all to show built-in buses).")
            return lines.joined(separator: "\n")
        }
        appendNodes(nodes, prefix: "", into: &lines)
        return lines.joined(separator: "\n")
    }

    private static func busSummary(_ snapshot: Snapshot) -> String {
        var parts: [String] = []
        if snapshot.usbBusCount > 0 { parts.append("\(snapshot.usbBusCount) USB") }
        if snapshot.thunderboltBusCount > 0 { parts.append("\(snapshot.thunderboltBusCount) Thunderbolt") }
        return parts.isEmpty ? "no buses found" : parts.joined(separator: ", ") + " buses idle"
    }

    private static func appendNodes(_ nodes: [Node], prefix: String, into lines: inout [String]) {
        for (index, node) in nodes.enumerated() {
            let isLast = index == nodes.count - 1
            let branch = isLast ? "└─ " : "├─ "
            var detail: [String] = [node.protocolLabel]
            if let speed = node.linkSpeedMbps {
                let speedStr = formatSpeed(mbps: speed)
                if !node.protocolLabel.contains(speedStr) {
                    detail.append(speedStr)
                }
            }
            if let ma = node.currentDrawMA {
                detail.append("\(ma) mA")
            } else if node.kind == .bus, let avail = node.powerAvailableMA {
                detail.append("up to \(avail) mA")
            }
            let vendorText = node.vendor.map { " (\($0))" } ?? ""
            var line = "\(prefix)\(branch)\(node.name)\(vendorText) — \(detail.joined(separator: " · "))"
            if node.isBottlenecked {
                let reason = node.bottleneckReason ?? "running below rated speed"
                line += "  [!] \(reason)"
            }
            lines.append(line)
            let childPrefix = prefix + (isLast ? "   " : "│  ")
            appendNodes(node.children, prefix: childPrefix, into: &lines)
        }
    }

    // MARK: - Helpers

    private static func trimmed(_ text: String?) -> String? {
        guard let text else { return nil }
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return clean.isEmpty ? nil : clean
    }

    private static func parseMilliamps(_ value: Any?) -> Int? {
        if let num = value as? NSNumber { return num.intValue > 0 ? num.intValue : nil }
        if let str = value as? String {
            let digits = str.prefix { $0.isNumber || $0 == " " }.trimmingCharacters(in: .whitespaces)
            if let parsed = Int(digits), parsed > 0 { return parsed }
        }
        return nil
    }

    private static func parseHexInt(_ text: String?) -> Int? {
        guard let text else { return nil }
        let token = text.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: " ").first.map(String.init) ?? ""
        if token.lowercased().hasPrefix("0x") {
            return Int(token.dropFirst(2), radix: 16)
        }
        return Int(token)
    }
}
