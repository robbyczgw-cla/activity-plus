import Foundation
import IOKit.ps
import Testing
@testable import ActivityCore

@Suite("USB & Thunderbolt topology")
struct USBTopologyTests {
    @Test func speedFormattingAndParsing() {
        #expect(USBTopology.formatSpeed(mbps: 1.5) == "1.5 Mbps")
        #expect(USBTopology.formatSpeed(mbps: 12) == "12 Mbps")
        #expect(USBTopology.formatSpeed(mbps: 480) == "480 Mbps")
        #expect(USBTopology.formatSpeed(mbps: 2_500) == "2.5 Gbps")
        #expect(USBTopology.formatSpeed(mbps: 5_000) == "5 Gbps")
        #expect(USBTopology.formatSpeed(mbps: 10_000) == "10 Gbps")
        #expect(USBTopology.formatSpeed(mbps: 20_000) == "20 Gbps")
        #expect(USBTopology.formatSpeed(mbps: 40_000) == "40 Gbps")
        #expect(USBTopology.formatSpeed(mbps: 80_000) == "80 Gbps")

        #expect(USBTopology.parseSpeedMbps("Up to 40 Gb/s") == 40_000)
        #expect(USBTopology.parseSpeedMbps("Up to 20 Gb/s x2") == 40_000)
        #expect(USBTopology.parseSpeedMbps("Up to 10 Gb/s x2") == 20_000)
        #expect(USBTopology.parseSpeedMbps("Up to 80 Gb/s") == 80_000)
        #expect(USBTopology.parseSpeedMbps("Up to 480 Mb/s") == 480)
        #expect(USBTopology.parseSpeedMbps("12 Mb/s") == 12)
        #expect(USBTopology.parseSpeedMbps("unknown") == nil)
    }

    @Test func usbTreeBuildingAndBottleneckDetection() throws {
        let slowSSD = USBTopology.RawUSBNode(
            registryID: 103,
            className: "IOUSBHostDevice",
            entryName: "External NVMe",
            productName: "Portable NVMe SSD",
            vendorName: "StorageCo",
            vendorID: 0x1234,
            productID: 0x5678,
            bcdUSB: 0x0320,
            deviceSpeed: 2, // USB 2.0 (480 Mbps) — bottlenecked!
            deviceClass: 0,
            locationID: 0x01110000,
            currentDrawMA: 500
        )
        let fastSSD = USBTopology.RawUSBNode(
            registryID: 104,
            className: "IOUSBHostDevice",
            entryName: "Fast NVMe",
            productName: "Pro NVMe SSD",
            vendorName: "StorageCo",
            vendorID: 0x1234,
            productID: 0x5679,
            bcdUSB: 0x0320,
            deviceSpeed: 4, // USB 3.1 / 10 Gbps — full speed
            deviceClass: 0,
            locationID: 0x01120000,
            currentDrawMA: 896
        )
        let keyboard = USBTopology.RawUSBNode(
            registryID: 105,
            className: "IOUSBHostDevice",
            entryName: "Mechanical Keyboard",
            productName: "Desk Keyboard",
            vendorName: "KeyCo",
            vendorID: 0x2345,
            productID: 0x0001,
            bcdUSB: 0x0200,
            deviceSpeed: 1, // USB 1.1 (12 Mbps) — normal for USB 2.0 keyboard
            deviceClass: 0,
            locationID: 0x01130000,
            currentDrawMA: 100
        )
        let hub = USBTopology.RawUSBNode(
            registryID: 102,
            className: "IOUSBHostDevice",
            entryName: "USB3 Hub",
            productName: "4-Port USB Hub",
            vendorName: "DockCo",
            vendorID: 0x05E3,
            productID: 0x0626,
            bcdUSB: 0x0310,
            deviceSpeed: 4,
            deviceClass: 9,
            locationID: 0x01100000,
            powerAvailableMA: 900,
            children: [slowSSD, fastSSD, keyboard]
        )
        let bus = USBTopology.RawUSBNode(
            registryID: 101,
            className: "AppleT6000USBXHCI",
            entryName: "AppleT6000USBXHCI@01000000",
            locationID: 0x01000000,
            powerAvailableMA: 3000,
            controllerProtocolRevision: "3.1",
            children: [hub]
        )

        let built = USBTopology.buildUSBTree(from: [bus])
        #expect(built.count == 1)
        let rootBus = try #require(built.first)
        #expect(rootBus.kind == .bus)
        #expect(rootBus.name == "USB 3.1 Bus")
        #expect(rootBus.protocolLabel == "USB 3.1 / 10 Gbps")
        #expect(rootBus.powerAvailableMA == 3000)
        #expect(rootBus.hasBottleneckInSubtree)
        #expect(rootBus.deviceCount == 4) // hub + 3 devices

        let builtHub = try #require(rootBus.children.first)
        #expect(builtHub.kind == .hub)
        #expect(builtHub.children.count == 3)

        let builtSlow = builtHub.children[0]
        #expect(builtSlow.isBottlenecked)
        #expect(builtSlow.capableProtocol == "USB 3.2")
        #expect(builtSlow.linkSpeedMbps == 480)
        #expect(builtSlow.currentDrawMA == 500)
        #expect(builtSlow.bottleneckReason?.contains("480 Mbps") == true)

        let builtFast = builtHub.children[1]
        #expect(!builtFast.isBottlenecked)
        #expect(builtFast.protocolLabel == "USB 3.1 / 10 Gbps")
        #expect(builtFast.currentDrawMA == 896)

        let builtKeyboard = builtHub.children[2]
        #expect(!builtKeyboard.isBottlenecked)
        #expect(builtKeyboard.protocolLabel == "USB 1.1")
        #expect(builtKeyboard.linkSpeedMbps == 12)
    }

    @Test func internalDeviceAndEmptyBusFiltering() throws {
        let t2 = USBTopology.RawUSBNode(
            registryID: 201,
            className: "IOUSBHostDevice",
            entryName: "Apple T2 Controller",
            productName: "Apple T2 Controller",
            vendorName: "Apple Inc.",
            vendorID: 0x05AC,
            bcdUSB: 0x0200,
            deviceSpeed: 2,
            builtIn: true
        )
        let internalKeyboard = USBTopology.RawUSBNode(
            registryID: 202,
            className: "IOUSBHostDevice",
            entryName: "Apple Internal Keyboard / Trackpad",
            productName: "Apple Internal Keyboard / Trackpad",
            vendorName: "Apple Inc.",
            vendorID: 0x05AC,
            bcdUSB: 0x0200,
            deviceSpeed: 1,
            nonRemovable: true
        )
        let externalAppleDisplay = USBTopology.RawUSBNode(
            registryID: 203,
            className: "IOUSBHostDevice",
            entryName: "Studio Display",
            productName: "Studio Display",
            vendorName: "Apple Inc.",
            vendorID: 0x05AC,
            bcdUSB: 0x0310,
            deviceSpeed: 4,
            builtIn: false,
            nonRemovable: false
        )
        let internalBus = USBTopology.RawUSBNode(
            registryID: 200,
            className: "AppleT6000USBXHCI",
            entryName: "AppleT6000USBXHCI@00000000",
            controllerProtocolRevision: "3.1",
            children: [t2, internalKeyboard]
        )
        let emptyBus = USBTopology.RawUSBNode(
            registryID: 210,
            className: "AppleT6000USBXHCI",
            entryName: "AppleT6000USBXHCI@02000000",
            controllerProtocolRevision: "3.1",
            children: []
        )
        let activeBus = USBTopology.RawUSBNode(
            registryID: 220,
            className: "AppleT6000USBXHCI",
            entryName: "AppleT6000USBXHCI@01000000",
            controllerProtocolRevision: "3.1",
            children: [externalAppleDisplay]
        )

        let snapshot = USBTopology.Snapshot(buses: USBTopology.buildUSBTree(from: [internalBus, emptyBus, activeBus]))

        // Default view omits empty buses and internal Apple T2/keyboard clutter,
        // while keeping real external Apple peripherals like Studio Display.
        let externalOnly = snapshot.filtered(includeInternal: false)
        #expect(externalOnly.count == 1)
        #expect(externalOnly[0].children.map(\.name) == ["Studio Display"])
        #expect(snapshot.deviceCount(includeInternal: false) == 1)

        // With Show internal enabled, all 3 buses and all internal devices appear.
        let all = snapshot.filtered(includeInternal: true)
        #expect(all.count == 3)
        #expect(snapshot.deviceCount(includeInternal: true) == 3)
    }

    @Test func thunderboltJSONParsingAndDaisyChain() throws {
        let json = """
        {
          "SPThunderboltDataType": [
            {
              "_name": "thunderboltusb4_bus_0",
              "device_name_key": "MacBook Pro",
              "vendor_name_key": "Apple Inc.",
              "route_string_key": "0",
              "receptacle_1_tag": {
                "current_speed_key": "Up to 40 Gb/s",
                "receptacle_id_key": "1",
                "receptacle_status_key": "receptacle_connected"
              },
              "_items": [
                {
                  "_name": "dock_device",
                  "device_name_key": "CalDigit TS4",
                  "vendor_name_key": "CalDigit, Inc.",
                  "mode_key": "Thunderbolt 4",
                  "current_speed_key": "Up to 20 Gb/s x2",
                  "route_string_key": "1",
                  "_items": [
                    {
                      "_name": "ssd_device",
                      "device_name_key": "Thunderbolt NVMe Enclosure",
                      "vendor_name_key": "DriveCo",
                      "mode_key": "Thunderbolt 3",
                      "current_speed_key": "Up to 20 Gb/s",
                      "max_speed_key": "Up to 40 Gb/s",
                      "route_string_key": "301"
                    }
                  ]
                }
              ]
            },
            {
              "_name": "thunderboltusb4_bus_1",
              "device_name_key": "MacBook Pro",
              "vendor_name_key": "Apple Inc.",
              "route_string_key": "0",
              "receptacle_1_tag": {
                "current_speed_key": "Up to 40 Gb/s",
                "receptacle_id_key": "2",
                "receptacle_status_key": "receptacle_no_devices_connected"
              }
            }
          ]
        }
        """

        let buses = USBTopology.parseThunderboltJSON(Data(json.utf8))
        #expect(buses.count == 2)
        let snapshot = USBTopology.Snapshot(buses: buses)
        #expect(snapshot.thunderboltBusCount == 2)

        // Idle port 2 is omitted by default.
        let filtered = snapshot.filtered(includeInternal: false)
        #expect(filtered.count == 1)
        let bus = try #require(filtered.first)
        #expect(bus.transport == .thunderbolt)
        #expect(bus.name == "Thunderbolt / USB4 · Port 1")
        #expect(bus.linkSpeedMbps == 40_000)

        let dock = try #require(bus.children.first)
        #expect(dock.kind == .hub)
        #expect(dock.name == "CalDigit TS4")
        #expect(dock.protocolLabel == "Thunderbolt 4")
        #expect(dock.linkSpeedMbps == 40_000)
        #expect(!dock.isBottlenecked)

        let daisySSD = try #require(dock.children.first)
        #expect(daisySSD.kind == .device)
        #expect(daisySSD.linkSpeedMbps == 20_000)
        #expect(daisySSD.isBottlenecked)
        #expect(daisySSD.capableProtocol == "40 Gbps")
    }

    @Test func systemProfilerUSBFallbackParsingAndCLIFormatting() throws {
        let json = """
        {
          "SPUSBDataType": [
            {
              "_name": "USB 3.1 Bus",
              "host_controller": "AppleUSBXHCITR",
              "_items": [
                {
                  "_name": "USB Audio Interface",
                  "manufacturer": "AudioCo",
                  "device_speed": "high_speed (480 Mb/s)",
                  "bus_power": "500",
                  "bus_power_used": "350",
                  "vendor_id": "0x1235",
                  "product_id": "0x8210",
                  "location_id": "0x01100000 / 1"
                }
              ]
            }
          ]
        }
        """

        let buses = USBTopology.parseUSBSystemProfilerJSON(Data(json.utf8))
        #expect(buses.count == 1)
        let device = try #require(buses[0].children.first)
        #expect(device.name == "USB Audio Interface")
        #expect(device.vendor == "AudioCo")
        #expect(device.protocolLabel == "USB 2.0")
        #expect(device.linkSpeedMbps == 480)
        #expect(device.currentDrawMA == 350)
        #expect(device.powerAvailableMA == 500)

        let cli = USBTopology.formatCLI(USBTopology.Snapshot(buses: buses))
        #expect(cli.contains("USB Audio Interface (AudioCo)"))
        #expect(cli.contains("350 mA"))

        let idleCLI = USBTopology.formatCLI(USBTopology.Snapshot(buses: [
            USBTopology.Node(id: "b0", name: "USB 3.1 Bus", kind: .bus, transport: .usb, protocolLabel: "USB 3.1 / 10 Gbps", isInternal: true)
        ]))
        #expect(idleCLI.contains("No external devices connected"))
        #expect(idleCLI.contains("1 USB buses idle"))
    }
}

@Suite("UPS power sources")
struct UPSTests {
    private var internalBatteryDescription: [String: Any] {
        [
            kIOPSTypeKey: kIOPSInternalBatteryType,
            kIOPSNameKey: "InternalBattery-0",
            kIOPSPowerSourceIDKey: 1001,
            kIOPSPowerSourceStateKey: kIOPSACPowerValue,
            kIOPSCurrentCapacityKey: 82,
            kIOPSMaxCapacityKey: 100,
            kIOPSIsChargingKey: true,
            kIOPSIsPresentKey: true,
            "Optimized Battery Charging Engaged": true,
        ]
    }

    @Test func upsOnACPowerAndCharging() throws {
        let upsOnAC: [String: Any] = [
            kIOPSTypeKey: kIOPSUPSType,
            kIOPSNameKey: "Back-UPS 1500",
            kIOPSPowerSourceIDKey: 2001,
            kIOPSTransportTypeKey: kIOPSUSBTransportType,
            kIOPSPowerSourceStateKey: kIOPSACPowerValue,
            kIOPSCurrentCapacityKey: 92,
            kIOPSMaxCapacityKey: 100,
            kIOPSIsChargingKey: true,
            kIOPSIsChargedKey: false,
            kIOPSIsPresentKey: true,
            kIOPSTimeToEmptyKey: 48,
            kIOPSTimeToFullChargeKey: 25,
            kIOPSVoltageKey: 27400, // 27.4 V in mV
            "Load": 18,
            "Output Power": 165.0,
            kIOPSBatteryHealthKey: "Good",
        ]

        let parsed = UPSSampler.parse(descriptions: [upsOnAC])
        #expect(parsed.count == 1)
        let ups = try #require(parsed.first)
        #expect(ups.id == "ups-2001")
        #expect(ups.name == "Back-UPS 1500")
        #expect(ups.transport == "USB")
        #expect(ups.powerState == .acPower)
        #expect(!ups.isOnBattery)
        #expect(ups.chargePercent == 92)
        #expect(ups.isCharging)
        #expect(!ups.isCharged)
        #expect(ups.timeToEmptyMinutes == 48)
        #expect(ups.timeToFullMinutes == 25)
        #expect(ups.loadPercent == 18)
        #expect(ups.outputWatts == 165.0)
        #expect(ups.voltage == 27.4)
        #expect(ups.batteryHealth == "Good")
    }

    @Test func upsOnBatteryPowerWithDerivedWattsAndInvalidTimeGuards() throws {
        let upsOnBattery: [String: Any] = [
            kIOPSTypeKey: kIOPSUPSType,
            kIOPSNameKey: "Smart-UPS 1000",
            kIOPSPowerSourceIDKey: 2002,
            kIOPSTransportTypeKey: kIOPSUSBTransportType,
            kIOPSPowerSourceStateKey: kIOPSBatteryPowerValue,
            kIOPSCurrentCapacityKey: 64,
            kIOPSMaxCapacityKey: 100,
            kIOPSIsChargingKey: false,
            kIOPSIsPresentKey: true,
            kIOPSTimeToEmptyKey: 32,
            kIOPSTimeToFullChargeKey: 65535, // unknown sentinel
            kIOPSVoltageKey: 24.0,           // direct volts
            kIOPSCurrentKey: -5000,          // -5 A in mA -> 120 W
            "Percent Load": 35,
        ]

        let parsed = UPSSampler.parse(descriptions: [upsOnBattery])
        #expect(parsed.count == 1)
        let ups = try #require(parsed.first)
        #expect(ups.powerState == .batteryPower)
        #expect(ups.isOnBattery)
        #expect(ups.chargePercent == 64)
        #expect(!ups.isCharging)
        #expect(ups.timeToEmptyMinutes == 32)
        #expect(ups.timeToFullMinutes == nil)
        #expect(ups.loadPercent == 35)
        #expect(ups.voltage == 24.0)
        #expect(ups.outputWatts == 120.0)

        let cli = UPSSampler.formatCLI(parsed)
        #expect(cli.contains("Smart-UPS 1000 (USB)"))
        #expect(cli.contains("Battery Power"))
        #expect(cli.contains("32m runtime"))
        #expect(cli.contains("load 35%"))
        #expect(cli.contains("120 W"))
    }

    @Test func multipleSourcesExcludeInternalBatteryAndAbsentUPS() throws {
        let absentUPS: [String: Any] = [
            kIOPSTypeKey: kIOPSUPSType,
            kIOPSNameKey: "Disconnected UPS",
            kIOPSIsPresentKey: false,
            kIOPSCurrentCapacityKey: 0,
            kIOPSMaxCapacityKey: 100,
        ]
        let upsOne: [String: Any] = [
            kIOPSTypeKey: kIOPSUPSType,
            kIOPSNameKey: "Rack UPS A",
            kIOPSPowerSourceIDKey: 3001,
            kIOPSPowerSourceStateKey: kIOPSACPowerValue,
            kIOPSCurrentCapacityKey: 100,
            kIOPSMaxCapacityKey: 100,
            kIOPSIsChargedKey: true,
            kIOPSTimeToEmptyKey: -1, // unknown -> nil
        ]
        let upsTwo: [String: Any] = [
            kIOPSTypeKey: kIOPSUPSType,
            kIOPSNameKey: "Desk UPS B",
            kIOPSPowerSourceIDKey: 3002,
            kIOPSPowerSourceStateKey: kIOPSBatteryPowerValue,
            kIOPSCurrentCapacityKey: 45,
            kIOPSMaxCapacityKey: 100,
            kIOPSTimeToEmptyKey: 14,
        ]

        let parsed = UPSSampler.parse(descriptions: [internalBatteryDescription, absentUPS, upsOne, upsTwo])
        #expect(parsed.map(\.name) == ["Rack UPS A", "Desk UPS B"])
        #expect(parsed[0].timeToEmptyMinutes == nil)
        #expect(parsed[0].isCharged)
        #expect(parsed[1].isOnBattery)
        #expect(parsed[1].timeToEmptyMinutes == 14)

        // Internal battery only -> empty UPS list.
        #expect(UPSSampler.parse(descriptions: [internalBatteryDescription]).isEmpty)
        #expect(UPSSampler.formatCLI([]).isEmpty)
    }

    @Test func upsNeverAffectsInternalBatterySampler() {
        let upsWithOptimizedFlag: [String: Any] = [
            kIOPSTypeKey: kIOPSUPSType,
            kIOPSNameKey: "External UPS",
            "Optimized Battery Charging Engaged": true,
        ]
        // UPS entry must never flip internal battery's optimized-charging state.
        #expect(!BatterySampler.optimizedChargingEngaged(in: [upsWithOptimizedFlag]))
        // Internal battery entry still works when both are present.
        #expect(BatterySampler.optimizedChargingEngaged(in: [upsWithOptimizedFlag, internalBatteryDescription]))
    }
}
