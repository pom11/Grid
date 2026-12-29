import Testing
import Foundation
@testable import Grid

// Failed reads must render "no value", never a stale or zero value.
// A fresh reader has performed no successful read, so it must not
// assert a value of 0 — 0% drawn is a claim, not an absence.

@Test @MainActor func freshCPUReaderHasNoValueYet() {
    // On main this is 0.0 — a fresh reader would draw a real "0%".
    // After the fix it is the -1 unavailable sentinel, like GPUReader.
    #expect(CPUReader().usage < 0)
}

@Test @MainActor func cpuSentinelMeansUnavailable() {
    let reader = CPUReader()
    #expect(!reader.isAvailable)
    reader.usage = 0.42
    #expect(reader.isAvailable)
    reader.usage = -1
    #expect(!reader.isAvailable)
}

// RAM and NET have no numeric sentinel — free/used and the two rates are
// legitimate zeros. Their honesty signal is a separate availability flag,
// false until the first fully-successful read computes something.

// TEMP-COMMENTED until RAMReader/NetworkReader.isAvailable land (next commit):
//
// @Test @MainActor func freshRAMReaderClaimsNothing() {
//     #expect(!RAMReader().isAvailable)
// }
//
// @Test @MainActor func freshNetworkReaderClaimsNothing() {
//     // First tick only builds the counter baseline — no rate exists yet,
//     // so an honest first frame is "no value", not "↑0B/s ↓0B/s".
//     #expect(!NetworkReader().isAvailable)
// }
