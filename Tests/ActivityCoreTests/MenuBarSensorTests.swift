import Foundation
import Testing
@testable import ActivityCore

@Suite("Menu bar sensor formatting", .serialized)
struct MenuBarSensorFormattingTests {
    @Test func formatsTemperatureInCelsiusAndFahrenheit() {
        let savedUnit = Format.temperatureUnit
        let savedLocale = Format.locale
        defer {
            Format.temperatureUnit = savedUnit
            Format.locale = savedLocale
        }
        Format.locale = nil

        let sensor = SensorReading(id: "hid:PMU tdie1", name: "CPU die 1", group: "CPU", kind: .temperature, value: 50.4)

        Format.temperatureUnit = .celsius
        #expect(MenuBarSensor.formatCompact(sensor, decimals: false) == "50°")
        #expect(MenuBarSensor.formatCompact(sensor, decimals: true) == "50.4°")
        #expect(MenuBarSensor.formatDetailed(sensor) == "50.4 °C")

        Format.temperatureUnit = .fahrenheit
        #expect(MenuBarSensor.formatCompact(sensor, decimals: false) == "123°")
        #expect(MenuBarSensor.formatCompact(sensor, decimals: true) == "122.7°")
        #expect(MenuBarSensor.formatDetailed(sensor) == "122.7 °F")
    }

    @Test func formatsPowerFanVoltageAndCurrent() {
        let savedLocale = Format.locale
        defer { Format.locale = savedLocale }
        Format.locale = nil

        let lowPower = SensorReading(id: "PG0C", name: "GPU", group: "GPU", kind: .power, value: 4.26)
        let highPower = SensorReading(id: "PSTR", name: "System total", group: "Other", kind: .power, value: 24.6)
        let fan = SensorReading(id: "F0Ac", name: "Fan 1", group: "Other", kind: .fan, value: 1849.6)
        let voltage = SensorReading(id: "VD0R", name: "DC In", group: "Power supply", kind: .voltage, value: 20.04)
        let current = SensorReading(id: "ID0R", name: "DC In", group: "Power supply", kind: .current, value: 1.37)

        #expect(MenuBarSensor.formatCompact(lowPower, decimals: false) == "4.3 W")
        #expect(MenuBarSensor.formatCompact(highPower, decimals: false) == "25 W")
        #expect(MenuBarSensor.formatCompact(highPower, decimals: true) == "24.6 W")
        #expect(MenuBarSensor.formatCompact(fan, decimals: false) == "1850 rpm")
        #expect(MenuBarSensor.formatCompact(voltage, decimals: false) == "20.0 V")
        #expect(MenuBarSensor.formatCompact(voltage, decimals: true) == "20.04 V")
        #expect(MenuBarSensor.formatCompact(current, decimals: false) == "1.4 A")
        #expect(MenuBarSensor.formatCompact(current, decimals: true) == "1.37 A")
        #expect(MenuBarSensor.formatCompact(nil) == "–")
    }
}

@Suite("Menu bar sensor logic")
struct MenuBarSensorLogicTests {
    @Test func computesNormalizedLevelsAndSeriesMax() {
        let cool = SensorReading(id: "t1", name: "CPU die 1", group: "CPU", kind: .temperature, value: 25)
        let warm = SensorReading(id: "t2", name: "CPU die 1", group: "CPU", kind: .temperature, value: 65)
        let hot = SensorReading(id: "t3", name: "CPU die 1", group: "CPU", kind: .temperature, value: 115)

        #expect(MenuBarSensor.level(for: cool) == 0)
        #expect(abs(MenuBarSensor.level(for: warm) - 0.5) < 0.0001)
        #expect(MenuBarSensor.level(for: hot) == 1)
        #expect(MenuBarSensor.seriesMax(for: warm) == 110)

        let fan = SensorReading(id: "F0Ac", name: "Left Fan", group: "Other", kind: .fan, value: 2500)
        let fanStat = SensorStats.Fan(name: "Left Fan", rpm: 2500, minRPM: 1200, maxRPM: 5000)
        #expect(abs(MenuBarSensor.level(for: fan, fans: [fanStat]) - 0.5) < 0.0001)
        #expect(MenuBarSensor.seriesMax(for: fan, fans: [fanStat]) == 5000)
        // Fallback when no fan maxRPM is reported.
        #expect(abs(MenuBarSensor.level(for: fan, fans: []) - (2500.0 / 6000.0)) < 0.0001)
        #expect(MenuBarSensor.seriesMax(for: fan, fans: []) == nil)

        // Fallback matching fan by SMC key index (F1Ac -> fans[1]).
        let fanByIndex = SensorReading(id: "F1Ac", name: "Renamed", group: "Other", kind: .fan, value: 3000)
        let fans = [
            SensorStats.Fan(name: "Fan 1", rpm: 1000, minRPM: 0, maxRPM: 4000),
            SensorStats.Fan(name: "Fan 2", rpm: 3000, minRPM: 0, maxRPM: 6000),
        ]
        #expect(abs(MenuBarSensor.level(for: fanByIndex, fans: fans) - 0.5) < 0.0001)
        #expect(MenuBarSensor.seriesMax(for: fanByIndex, fans: fans) == 6000)

        let power = SensorReading(id: "PSTR", name: "System total", group: "Other", kind: .power, value: 30)
        #expect(abs(MenuBarSensor.level(for: power) - 0.5) < 0.0001)
        #expect(MenuBarSensor.seriesMax(for: power) == nil)

        let voltage = SensorReading(id: "VD0R", name: "DC In", group: "Power supply", kind: .voltage, value: 12)
        #expect(abs(MenuBarSensor.level(for: voltage) - 0.5) < 0.0001)
        #expect(MenuBarSensor.seriesMax(for: voltage) == nil)

        let current = SensorReading(id: "ID0R", name: "DC In", group: "Power supply", kind: .current, value: 5)
        #expect(abs(MenuBarSensor.level(for: current) - 0.5) < 0.0001)
        #expect(MenuBarSensor.seriesMax(for: current) == nil)
    }

    @Test func findsSensorByID() {
        let readings = [
            SensorReading(id: "hid:PMU tdie1", name: "CPU die 1", group: "CPU", kind: .temperature, value: 48),
            SensorReading(id: "F0Ac", name: "Fan 1", group: "Other", kind: .fan, value: 1500),
        ]
        #expect(MenuBarSensor.find(id: "hid:PMU tdie1", in: readings)?.name == "CPU die 1")
        #expect(MenuBarSensor.find(id: "F0Ac", in: readings)?.value == 1500)
        #expect(MenuBarSensor.find(id: "missing", in: readings) == nil)
        #expect(MenuBarSensor.find(id: "", in: readings) == nil)
        #expect(MenuBarSensor.find(id: nil, in: readings) == nil)
    }

    @Test func generatesCompactShortLabels() {
        #expect(MenuBarSensor.shortLabel(name: "CPU performance core 3", id: "hid:pACC3") == "P-Core 3")
        #expect(MenuBarSensor.shortLabel(name: "CPU efficiency core 1", id: "hid:eACC1") == "E-Core 1")
        #expect(MenuBarSensor.shortLabel(name: "GPU core 2", id: "hid:gpu2") == "GPU 2")
        #expect(MenuBarSensor.shortLabel(name: "Neural engine 1", id: "hid:ane1") == "ANE 1")
        #expect(MenuBarSensor.shortLabel(name: "Battery", id: "TB0T") == "BAT")
        #expect(MenuBarSensor.shortLabel(name: "NAND", id: "TH0x") == "NAND")
        #expect(MenuBarSensor.shortLabel(name: nil, id: "TC0P") == "TC0P")
        #expect(MenuBarSensor.shortLabel(name: nil, id: nil) == "")
        #expect(MenuBarSensor.shortLabel(name: "VeryLongCustomSensorName", id: "X").count <= 10)
    }

    @Test func filtersAndGroupsSensors() {
        let readings = [
            SensorReading(id: "hid:PMU tdie1", name: "CPU die 1", group: "CPU", kind: .temperature, value: 52),
            SensorReading(id: "TB0T", name: "Battery", group: "Battery", kind: .temperature, value: 31),
            SensorReading(id: "F0Ac", name: "Fan 1", group: "Other", kind: .fan, value: 1200),
            SensorReading(id: "PSTR", name: "System total", group: "Other", kind: .power, value: 18),
            SensorReading(id: "T99Z", name: "T99Z", group: "Other", kind: .temperature, value: 40),
        ]

        // Default hides unnamed raw SMC keys (where name == id) and groups by kind in canonical order.
        let all = MenuBarSensor.grouped(readings)
        #expect(all.map(\.id) == ["kind:temperature", "kind:fan", "kind:power"])
        #expect(all[0].readings.map(\.id) == ["TB0T", "hid:PMU tdie1"])

        // Filtering to a single kind groups by hardware group.
        let temps = MenuBarSensor.grouped(readings, kind: .temperature)
        #expect(temps.map(\.title) == ["Battery", "CPU"])

        // Searching matches raw keys even when includeUnnamed is false.
        let rawSearch = MenuBarSensor.grouped(readings, query: "T99Z")
        #expect(rawSearch.flatMap(\.readings).map(\.id) == ["T99Z"])

        // includeUnnamed shows raw keys without a search query.
        let withRaw = MenuBarSensor.grouped(readings, kind: .temperature, includeUnnamed: true)
        #expect(withRaw.flatMap(\.readings).count == 3)
    }

    @Test func sensorHistoryBufferTracksOnlyConfiguredIDs() {
        var buffer = SensorHistoryBuffer(capacity: 3)
        let s1 = SensorReading(id: "hid:PMU tdie1", name: "CPU die 1", group: "CPU", kind: .temperature, value: 45)
        let s2 = SensorReading(id: "PSTR", name: "System total", group: "Other", kind: .power, value: 15)

        // Zero overhead when nothing is tracked.
        buffer.record([s1, s2], tracking: [])
        #expect(buffer.trackedCount == 0)
        #expect(buffer.values(for: s1.id).isEmpty)

        // Tracks only s1 and enforces ring-buffer capacity.
        for v in [45.0, 50.0, 55.0, 60.0] {
            let sample = SensorReading(id: s1.id, name: s1.name, group: s1.group, kind: s1.kind, value: v)
            buffer.record([sample, s2], tracking: [s1.id])
        }
        #expect(buffer.trackedCount == 1)
        #expect(buffer.values(for: s1.id) == [50.0, 55.0, 60.0])
        #expect(buffer.values(for: s2.id).isEmpty)

        // Prunes removed sensor IDs immediately.
        buffer.record([s1, s2], tracking: [s2.id])
        #expect(buffer.trackedCount == 1)
        #expect(buffer.values(for: s1.id).isEmpty)
        #expect(buffer.values(for: s2.id) == [15.0])

        // Clearing tracked IDs frees all entries.
        buffer.prune(keeping: [])
        #expect(buffer.trackedCount == 0)
    }

    @Test func settingsBackupPreservesMenuBarSensorItems() throws {
        // Simulates the JSON payload stored under UserDefaults key "menuBarItems".
        let payload: [[String: Any]] = [
            ["module": "cpu", "style": "text"],
            ["module": "sensor", "style": "labeled", "sensorID": "hid:PMU tdie1", "sensorLabel": "CPU die 1", "customLabel": "DIE1"],
        ]
        let menuBarData = try JSONSerialization.data(withJSONObject: payload)
        let exported = try SettingsBackup.export([
            "menuBarItems": menuBarData,
            "settingsTab": "menuBar",
            "NSWindow Frame main": "0 0 800 600",
        ])

        let restored = try SettingsBackup.settings(from: exported)
        #expect(restored["settingsTab"] == nil)
        #expect(restored["NSWindow Frame main"] == nil)

        let restoredData = try #require(restored["menuBarItems"] as? Data)
        let decoded = try #require(JSONSerialization.jsonObject(with: restoredData) as? [[String: Any]])
        #expect(decoded.count == 2)
        #expect(decoded[0]["module"] as? String == "cpu")
        #expect(decoded[0]["sensorID"] == nil)
        #expect(decoded[1]["module"] as? String == "sensor")
        #expect(decoded[1]["sensorID"] as? String == "hid:PMU tdie1")
        #expect(decoded[1]["sensorLabel"] as? String == "CPU die 1")
        #expect(decoded[1]["customLabel"] as? String == "DIE1")
    }
}
