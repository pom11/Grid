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

@Test @MainActor func freshRAMReaderClaimsNothing() {
    #expect(!RAMReader().isAvailable)
}

@Test @MainActor func freshNetworkReaderClaimsNothing() {
    // First tick only builds the counter baseline — no rate exists yet,
    // so an honest first frame is "no value", not "↑0B/s ↓0B/s".
    #expect(!NetworkReader().isAvailable)
}

// MARK: - percentItem: the one decision every % item makes

@Test func percentItemUnavailableIsNoValueNotZero() {
    let pi = CombinedMenuBarView.percentItem(usage: 0, available: false)
    #expect(pi.text == "--")
    // pct -1 is what routes dotMatrix away from drawing 0 dots (= fake 0%).
    #expect(pi.pct == -1)
    #expect(pi.color == .secondaryLabelColor)
}

@Test func percentItemAvailableDrawsTheMeasuredValue() {
    let pi = CombinedMenuBarView.percentItem(usage: 0.42, available: true)
    #expect(pi.pct == 0.42)
    #expect(pi.text == "42%")
    #expect(pi.color == CombinedMenuBarView.heat(0.42))
    // A real, honest 0% still draws 0%:
    let zero = CombinedMenuBarView.percentItem(usage: 0, available: true)
    #expect(zero.text == "0%")
    #expect(zero.pct == 0)
}
