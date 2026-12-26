import Testing
import Foundation
@testable import Grid

// MARK: - Disk color rule (by FREE space, not heat())

@Test func diskHeatRealCaseIsNormal() {
    // Measured Mac: total 494.4 GB, important-usage free 92.4 GB.
    // Old heat() called this red (81% used); free-space rule says normal.
    #expect(CombinedMenuBarView.diskHeat(free: 92_400_236_768, total: 494_384_795_648) == .normal)
}

@Test func diskHeatThresholds() {
    let total: UInt64 = 1_000_000_000_000
    #expect(CombinedMenuBarView.diskHeat(free: 200_000_000_000, total: total) == .normal)
    // 15% free and up is normal
    #expect(CombinedMenuBarView.diskHeat(free: 150_000_000_000, total: total) == .normal)
    // below 15% is yellow
    #expect(CombinedMenuBarView.diskHeat(free: 140_000_000_000, total: total) == .yellow)
    // 10% exactly is still yellow (not below 10%)
    #expect(CombinedMenuBarView.diskHeat(free: 100_000_000_000, total: total) == .yellow)
    // below 10% is orange
    #expect(CombinedMenuBarView.diskHeat(free: 90_000_000_000, total: total) == .orange)
    // below 5% is red
    #expect(CombinedMenuBarView.diskHeat(free: 40_000_000_000, total: total) == .red)
}

@Test func diskHeatAbsoluteFloorIsRed() {
    // 256 GB volume, 19 GB free = 7.4% — orange by ratio, but red
    // because free is under the 20 GB absolute floor.
    let total: UInt64 = 256_000_000_000
    #expect(CombinedMenuBarView.diskHeat(free: 19_000_000_000, total: total) == .red)
    // 20 GB exactly is not "below 20 GB": 7.8% ratio stays orange
    #expect(CombinedMenuBarView.diskHeat(free: 20_000_000_000, total: total) == .orange)
}

@Test func diskHeatTotalZeroIsSecondary() {
    #expect(CombinedMenuBarView.diskHeat(free: 0, total: 0) == .secondary)
    #expect(CombinedMenuBarView.diskHeat(free: 50_000_000_000, total: 0) == .secondary)
}

// MARK: - Dot grid never lies at the edges

@Test func dotCountRealCase() {
    let total: UInt64 = 494_384_795_648
    let free: UInt64 = 92_400_236_768
    let pct = Double(total - free) / Double(total)
    #expect(CombinedMenuBarView.dotCount(pct: pct) == 13)
}

@Test func dotCountEdges() {
    #expect(CombinedMenuBarView.dotCount(pct: 0) == 0)
    #expect(CombinedMenuBarView.dotCount(pct: -1) == 0)
    // any usage at all shows at least one dot
    #expect(CombinedMenuBarView.dotCount(pct: 0.001) == 1)
    #expect(CombinedMenuBarView.dotCount(pct: 0.02) == 1)
    // mid-range still rounds normally
    #expect(CombinedMenuBarView.dotCount(pct: 0.5) == 8)
    // all 16 only when free is under 1%: exactly 1% free is not "under"
    #expect(CombinedMenuBarView.dotCount(pct: 0.99) == 15)
    #expect(CombinedMenuBarView.dotCount(pct: 0.995) == 16)
    #expect(CombinedMenuBarView.dotCount(pct: 1.0) == 16)
}

// MARK: - Short free-space text for the dot-matrix style

@Test func formatDiskFree() {
    #expect(StatsFormatter.diskFree(92_400_236_768) == "92G")
    #expect(StatsFormatter.diskFree(20_000_000_000) == "20G")
    #expect(StatsFormatter.diskFree(0) == "0G")
    #expect(StatsFormatter.diskFree(999_000_000_000) == "999G")
    // 1000 GB and up switch to terabytes with one decimal
    #expect(StatsFormatter.diskFree(1_200_000_000_000) == "1.2T")
    // a value that would round to 1000G shows as terabytes instead
    #expect(StatsFormatter.diskFree(999_900_000_000) == "1.0T")
}

// MARK: - DiskReader arithmetic

@Test func deriveUsageNormal() {
    let r = DiskReader.deriveUsage(total: 494_384_795_648,
                                   importantFree: 92_400_236_768,
                                   plainFree: 82_100_000_000)
    #expect(r?.total == 494_384_795_648)
    #expect(r?.free == 92_400_236_768)
    #expect(r?.used == 494_384_795_648 - 92_400_236_768)
}

@Test func deriveUsageImportantZeroOrNilUsesPlain() {
    let zero = DiskReader.deriveUsage(total: 500_000_000_000,
                                      importantFree: 0,
                                      plainFree: 80_000_000_000)
    #expect(zero?.free == 80_000_000_000)
    #expect(zero?.used == 420_000_000_000)
    let nilFree = DiskReader.deriveUsage(total: 500_000_000_000,
                                         importantFree: nil,
                                         plainFree: 80_000_000_000)
    #expect(nilFree?.free == 80_000_000_000)
}

@Test func deriveUsageClampsFreeAboveTotal() {
    // free must never exceed total; used must not underflow UInt64
    let r = DiskReader.deriveUsage(total: 100_000_000_000,
                                   importantFree: 120_000_000_000,
                                   plainFree: 0)
    #expect(r?.free == 100_000_000_000)
    #expect(r?.used == 0)
}

@Test func deriveUsageTotalZeroKeepsLastValue() {
    // nil result = caller keeps the previous reading
    #expect(DiskReader.deriveUsage(total: 0, importantFree: 10, plainFree: 10) == nil)
    #expect(DiskReader.deriveUsage(total: nil, importantFree: 10, plainFree: 10) == nil)
    #expect(DiskReader.deriveUsage(total: -1, importantFree: 0, plainFree: 0) == nil)
}
