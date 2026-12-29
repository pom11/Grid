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
