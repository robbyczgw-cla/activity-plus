import Darwin
import Foundation
import Testing
@testable import ActivityCore

@Suite("Universal architecture compatibility")
struct UniversalArchTests {
    @Test func coreTopologyFallsBackWhenPerfLevelsAbsent() {
        let reader = SysctlReader(
            int: { key in key == "hw.logicalcpu" ? 12 : nil },
            string: { _ in nil }
        )
        let topology = CoreTopology.read(reader)
        #expect(topology.clusters.count == 1)
        #expect(topology.clusters[0].name == "CPU")
        #expect(topology.clusters[0].kind == .unknown)
        #expect(topology.clusters[0].cpus == 0..<12)
        #expect(topology.totalCores == 12)
        #expect(topology.efficiencyCores == 0)
        #expect(!topology.isClassic)
        #expect(topology.cluster(forCPU: 0)?.letter == "C")
        #expect(topology.cluster(forCPU: 11)?.name == "CPU")
    }

    @Test func coreTopologySingleUnnamedPerfLevelIsUniformCPU() {
        let ints: [String: Int] = [
            "hw.nperflevels": 1,
            "hw.perflevel0.logicalcpu": 16,
            "hw.logicalcpu": 16,
        ]
        let reader = SysctlReader(int: { ints[$0] }, string: { _ in nil })
        let topology = CoreTopology.read(reader)
        #expect(topology.clusters.count == 1)
        #expect(topology.clusters[0].name == "CPU")
        #expect(topology.clusters[0].kind == .unknown)
        #expect(topology.clusters[0].cpus == 0..<16)
        #expect(topology.totalCores == 16)
        #expect(topology.efficiencyCores == 0)
        #expect(!topology.isClassic)
    }

    @Test func coreTopologyFittedHandlesUniformCounts() {
        let empty = CoreTopology(clusters: [])
        let fitted = empty.fitted(to: 8)
        #expect(fitted.clusters.count == 1)
        #expect(fitted.clusters[0].name == "CPU")
        #expect(fitted.clusters[0].kind == .unknown)
        #expect(fitted.clusters[0].cpus == 0..<8)
        #expect(!fitted.isClassic)
    }

    @Test func nanosPerTickFromMachTimebase() {
        let intel = mach_timebase_info_data_t(numer: 1, denom: 1)
        #expect(Sys.nanosPerTick(from: intel) == 1.0)

        let appleSilicon = mach_timebase_info_data_t(numer: 125, denom: 3)
        #expect(abs(Sys.nanosPerTick(from: appleSilicon) - (125.0 / 3.0)) < 1e-9)

        let invalid = mach_timebase_info_data_t(numer: 0, denom: 0)
        #expect(Sys.nanosPerTick(from: invalid) == 1.0)

        #expect(Sys.nanosPerTick.isFinite)
        #expect(Sys.nanosPerTick > 0)
        #if arch(x86_64)
        #expect(Sys.nanosPerTick == 1.0)
        #endif
    }

    @Test func chipPowerAndIOReportNilSafety() {
        let empty = ChipPower()
        #expect(empty.cpuWatts == nil)
        #expect(empty.gpuWatts == nil)
        #expect(empty.aneWatts == nil)
        #expect(empty.dramWatts == nil)
        #expect(empty.efficiencyMHz == nil)
        #expect(empty.performanceMHz == nil)
        #expect(empty.gpuMHz == nil)
        #expect(empty.gpuMaxMHz == nil)

        #if arch(arm64)
        #expect(IOReportSampler.isSupported)
        #else
        #expect(!IOReportSampler.isSupported)
        let sampler = IOReportSampler()
        #expect(sampler.sample() == ChipPower())
        #expect(sampler.channelDump().isEmpty)
        let tables = IOReportSampler.loadFrequencyTables()
        #expect(tables.efficiency.isEmpty && tables.performance.isEmpty && tables.gpu.isEmpty)
        #endif
    }

    @Test func smcStructLayoutAndDecoding() {
        // Kernel AppleSMC user-client expects an exact 80-byte SMCKeyData_t on both arm64 and x86_64.
        #expect(MemoryLayout<SensorSampler.SMCKeyData>.size == 80)

        // sp78: signed 8.8 big-endian fixed-point (Intel temperatures)
        let tempBytes: [UInt8] = [0x3C, 0x80] // 60.5 C
        #expect(SensorSampler.decodeSMC(type: "sp78", data: tempBytes) == 60.5)
        let negBytes: [UInt8] = [0xFE, 0x00] // -2.0 C
        #expect(SensorSampler.decodeSMC(type: "sp78", data: negBytes) == -2.0)

        // flt : IEEE-754 little-endian Float32 (Apple silicon & T2 Intel Macs)
        let floatVal: Float = 54.25
        let floatBytes = withUnsafeBytes(of: floatVal.bitPattern.littleEndian) { Array($0) }
        #expect(SensorSampler.decodeSMC(type: "flt ", data: floatBytes) == 54.25)

        // fpe2: unsigned 14.2 big-endian fixed-point (Intel fan RPM)
        let fanBytes: [UInt8] = [0x1D, 0x4C] // 7500 / 4 = 1875 RPM
        #expect(SensorSampler.fanRPM(("fpe2", fanBytes)) == 1875.0)
        #expect(SensorSampler.fanRPM(("flt ", floatBytes)) == 54.25)

        // Invalid / truncated payloads return nil safely
        #expect(SensorSampler.decodeSMC(type: "sp78", data: [0x3C]) == nil)
        #expect(SensorSampler.decodeSMC(type: "flt ", data: [0x00, 0x00]) == nil)
        #expect(SensorSampler.decodeSMC(type: "????", data: [0x01, 0x02, 0x03, 0x04]) == nil)
    }
}
