import Testing
import Foundation
@testable import Grid

// MARK: - RAMReader.usedBytes

@Test func ramUsedMatchesActivityMonitorFormula() {
    // (internal - purgeable) + wire + compressor, in 4096-byte pages.
    let used = RAMReader.usedBytes(
        internalPages: 1_000_000, purgeablePages: 100_000,
        wirePages: 200_000, compressorPages: 150_000,
        pageSize: 4096, totalBytes: 16 * 1_024 * 1_024 * 1_024)
    #expect(used == 1_250_000 * 4096)
}

@Test func ramUsedClampsAtZero() {
    // Internal below purgeable must not underflow; result clamps at 0.
    let used = RAMReader.usedBytes(
        internalPages: 5, purgeablePages: 10,
        wirePages: 0, compressorPages: 0,
        pageSize: 4096, totalBytes: 16 * 1_024 * 1_024 * 1_024)
    #expect(used == 0)
}

@Test func ramUsedClampsAtTotal() {
    let total = UInt64(4_100_000) * 4096
    let used = RAMReader.usedBytes(
        internalPages: 4_000_000, purgeablePages: 0,
        wirePages: 100_000, compressorPages: 100_000,
        pageSize: 4096, totalBytes: total)
    #expect(used == total)
}

@Test func ramUsedNoOverflowWithAbsurdCounts() {
    // Extreme page counts must saturate to total, never wrap or crash.
    let total = 16 * 1_024 * 1_024 * 1_024
    let used = RAMReader.usedBytes(
        internalPages: UInt64.max, purgeablePages: 0,
        wirePages: 1, compressorPages: 0,
        pageSize: 4096, totalBytes: UInt64(total))
    #expect(used == UInt64(total))
}

// MARK: - StatsFormatter.memoryGB (GiB)

@Test func memoryGBIsGibibytes() {
    // 38654705664 bytes = exactly 36 GiB — must read 36.00.
    #expect(StatsFormatter.memoryGB(38_654_705_664) == "36.00")
    #expect(StatsFormatter.memoryGB(0) == "0.00")
    #expect(StatsFormatter.memoryGB(1_073_741_824) == "1.00")
    // 7_340_032 KiB = 7_516_193_024 bytes = 7.0004 GiB.
    #expect(StatsFormatter.memoryGB(7_340_032 * 1024) == "7.00")
    #expect(StatsFormatter.memoryGB(8_660_992 * 1024) == "8.26")
}

// MARK: - NetworkReader.isCounted

@Test func networkCountsPhysicalEnInterfacesOnly() {
    #expect(NetworkReader.isCounted(name: "en0"))
    #expect(NetworkReader.isCounted(name: "en5"))
    #expect(NetworkReader.isCounted(name: "en1"))
    #expect(!NetworkReader.isCounted(name: "lo0"))
    #expect(!NetworkReader.isCounted(name: "bridge0"))
    #expect(!NetworkReader.isCounted(name: "bridge100"))
    #expect(!NetworkReader.isCounted(name: "vmenet0"))
    #expect(!NetworkReader.isCounted(name: "utun3"))
    #expect(!NetworkReader.isCounted(name: "awdl0"))
    #expect(!NetworkReader.isCounted(name: "llw0"))
    #expect(!NetworkReader.isCounted(name: "ap1"))
    #expect(!NetworkReader.isCounted(name: "anpi0"))
    // "en"-ish names that are not physical en<digits> interfaces
    #expect(!NetworkReader.isCounted(name: "en"))
    #expect(!NetworkReader.isCounted(name: "enx20c9ab"))
    #expect(!NetworkReader.isCounted(name: ""))
}

// MARK: - NetworkReader.perInterfaceDelta (no spikes on backwards counters)

@Test func networkPerInterfaceDeltaSumsIndependentInterfaces() {
    let prev: [String: (inBytes: UInt64, outBytes: UInt64)] = [
        "en0": (inBytes: 1_000, outBytes: 500),
        "en5": (inBytes: 2_000, outBytes: 0),
    ]
    let cur: [String: (inBytes: UInt64, outBytes: UInt64)] = [
        "en0": (inBytes: 3_000, outBytes: 800),
        "en5": (inBytes: 2_500, outBytes: 100),
    ]
    let delta = NetworkReader.perInterfaceDelta(prev: prev, cur: cur, elapsed: 2)
    #expect(delta.inBytes == 2_000 + 500)
    #expect(delta.outBytes == 300 + 100)
}

@Test func networkBackwardsCounterGivesZeroNotSpike() {
    // en0 removed mid-flight: its counters vanish (cur < prev). It must
    // contribute 0 while the still-present interface keeps counting.
    let prev: [String: (inBytes: UInt64, outBytes: UInt64)] = [
        "en0": (inBytes: 9_000, outBytes: 9_000),
        "en5": (inBytes: 1_000, outBytes: 1_000),
    ]
    let cur: [String: (inBytes: UInt64, outBytes: UInt64)] = [
        "en5": (inBytes: 1_500, outBytes: 1_200),
    ]
    let delta = NetworkReader.perInterfaceDelta(prev: prev, cur: cur, elapsed: 2)
    #expect(delta.inBytes == 500)
    #expect(delta.outBytes == 200)
}

@Test func networkCounterGoingBackwardsOnOneInterfaceGivesZeroForIt() {
    let prev: [String: (inBytes: UInt64, outBytes: UInt64)] = [
        "en0": (inBytes: 1_000_000, outBytes: 1_000),
        "en5": (inBytes: 1_000_000, outBytes: 0),
    ]
    let cur: [String: (inBytes: UInt64, outBytes: UInt64)] = [
        "en0": (inBytes: 500, outBytes: 1_000),   // reset backwards
        "en5": (inBytes: 1_000_000, outBytes: 0), // unchanged
    ]
    let delta = NetworkReader.perInterfaceDelta(prev: prev, cur: cur, elapsed: 2)
    #expect(delta.inBytes == 0)
    #expect(delta.outBytes == 0)
}

@Test func networkNewInterfaceBaselineIsZero() {
    // First sample for a new interface must contribute nothing.
    let prev: [String: (inBytes: UInt64, outBytes: UInt64)] = [:]
    let cur: [String: (inBytes: UInt64, outBytes: UInt64)] = [
        "en4": (inBytes: 50_000_000, outBytes: 50_000_000),
    ]
    let delta = NetworkReader.perInterfaceDelta(prev: prev, cur: cur, elapsed: 2)
    #expect(delta.inBytes == 0)
    #expect(delta.outBytes == 0)
}

@Test func networkCounterWrapKeepsTheRealDelta() {
    // 32-bit counter 1 MB below the 4 GiB limit, then 3 MB past it.
    let limit: UInt64 = 4_294_967_296
    #expect(NetworkReader.counterDelta(
        prev: limit - 1_000_000, cur: 3_000_000, elapsed: 2) == 4_000_000)
    // The same step in 1 ms is faster than any link we support: a reset.
    #expect(NetworkReader.counterDelta(
        prev: limit - 1_000_000, cur: 3_000_000, elapsed: 0.001) == 0)
    #expect(NetworkReader.counterDelta(
        prev: limit - 1_000_000, cur: 3_000_000, elapsed: 0) == 0)
}

// MARK: - NetworkReader.rates

@Test func networkRatesNormalDelta() {
    let r = NetworkReader.rates(inDelta: 10_000_000, outDelta: 2_000_000, elapsed: 2.0)
    #expect(r.download == 5_000_000)
    #expect(r.upload == 1_000_000)
}

@Test func networkRatesGuardBadElapsed() {
    // First-tick / clock-skew guards: zero, never NaN or a crash.
    let z = NetworkReader.rates(inDelta: 500, outDelta: 500, elapsed: 0)
    #expect(z.download == 0 && z.upload == 0)
    let n = NetworkReader.rates(inDelta: 500, outDelta: 500, elapsed: -1)
    #expect(n.download == 0 && n.upload == 0)
    let i = NetworkReader.rates(inDelta: 500, outDelta: 500, elapsed: .infinity)
    #expect(i.download == 0 && i.upload == 0)
    let nan = NetworkReader.rates(inDelta: 500, outDelta: 500, elapsed: .nan)
    #expect(nan.download == 0 && nan.upload == 0)
}

@Test func networkRatesAfterSleepGapIsSane() {
    // A 2-hour gap (sleep) with a small delta must not spike.
    let r = NetworkReader.rates(inDelta: 100, outDelta: 50_000_000, elapsed: 7200)
    #expect(r.download == 0)
    #expect(r.upload == 6_944)
}

@Test func networkRatesSaturateInsteadOfCrashing() {
    let r = NetworkReader.rates(inDelta: UInt64.max, outDelta: 0, elapsed: 0.000001)
    #expect(r.download == UInt64.max)  // saturated, not a trap
    #expect(r.upload == 0)
}

// MARK: - CPUReader.usage (wrapping per-core deltas)

@Test func cpuUsageNormalDeltas() {
    let prev: [[UInt32]] = [[100, 100, 100, 100]]          // user, sys, idle, nice
    let cur: [[UInt32]] = [[120, 110, 170, 100]]           // +20 +10 +70 +0
    let u = CPUReader.usage(current: cur, previous: prev)
    #expect(u == 0.3)
}

@Test func cpuUsageSumsMultipleCores() {
    let prev: [[UInt32]] = [[0, 0, 0, 0], [0, 0, 0, 0]]
    let cur: [[UInt32]] = [[10, 0, 30, 0], [5, 5, 30, 0]]  // 20 active / 80 total
    let u = CPUReader.usage(current: cur, previous: prev)
    #expect(u == 0.25)
}

@Test func cpuUsageHandlesWrappedTicks() {
    // Per-core 32-bit tick counters wrapping must not trap (UInt64
    // subtraction used to crash here) and must keep the ratio right.
    let big: UInt32 = 4_000_000_000
    let wrapped: UInt32 = 100_000_000   // passed zero once: 2^32 - big + wrapped
    let prev: [[UInt32]] = [[big, 0, big, 0]]
    let cur: [[UInt32]] = [[wrapped, 0, wrapped, 0]]
    let u = CPUReader.usage(current: cur, previous: prev)
    let wrapDelta = UInt64(wrapped &- big)   // wrapping per-core delta
    #expect(u == Double(wrapDelta) / (2 * Double(wrapDelta)))  // 50%: user vs idle
}

@Test func cpuUsageZeroTotalReturnsNil() {
    let prev: [[UInt32]] = [[7, 7, 7, 7]]
    let cur: [[UInt32]] = [[7, 7, 7, 7]]
    #expect(CPUReader.usage(current: cur, previous: prev) == nil)
}

@Test func cpuUsageCoreCountChangeReturnsNil() {
    // Offline/online cores: re-baseline rather than compare mismatched arrays.
    let prev: [[UInt32]] = [[10, 0, 30, 0], [10, 0, 30, 0]]
    let cur: [[UInt32]] = [[20, 0, 60, 0]]
    #expect(CPUReader.usage(current: cur, previous: prev) == nil)
    let empty = CPUReader.usage(current: [], previous: [])
    #expect(empty == nil)
}

// MARK: - GPUReader.usageValue

@Test func gpuUsageValueUnavailableWhenNil() {
    #expect(GPUReader.usageValue(utilization: nil) == -1)
}

@Test func gpuUsageValueClampsToUnitRange() {
    #expect(GPUReader.usageValue(utilization: 42) == 0.42)
    #expect(GPUReader.usageValue(utilization: 150) == 1.0)
    #expect(GPUReader.usageValue(utilization: -5) == 0.0)
}
