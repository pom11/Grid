import Testing
import Foundation
@testable import Grid

// Finding 8: GridTab cached the WHOLE AppConfig while its window was
// open and re-saved that cached copy on every change, silently
// reverting any section a concurrent writer had since saved (monitor
// toggle, hotkey). saveGridFields now re-reads from disk and touches
// only the Grid tab's own keys.

@Test func saveGridFieldsKeepsOtherKeysAndWritesOwn() throws {
    let dir = FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }
    let url = dir.appendingPathComponent("config.json")

    // Disk as it was when the Grid tab opened (onAppear).
    var base = AppConfig()
    base.monitor.showCPU = false
    base.grid.margin = 6
    try base.save(to: url)
    let cached = AppConfig.load(from: url)   // GridTab's @State copy

    // The user flips the menu-bar monitor toggle in the meantime.
    var other = AppConfig.load(from: url)
    other.monitor.showCPU = true
    try other.save(to: url)

    // The Grid tab then changes its own margin -- before this fix it
    // saved the whole stale copy and rolled showCPU back to false.
    var edited = cached
    edited.grid.margin = 12
    edited.displayGrids = [AppConfig.DisplayGridConfig(
        displayIndex: 0, preset: .wide, vertical: false)]
    #expect(throws: Never.self) {
        try AppConfig.saveGridFields(from: edited, to: url)
    }

    // monitor.showCPU stays as the OTHER writer left it -- no revert.
    let reread = AppConfig.load(from: url)
    #expect(reread.monitor.showCPU == true)
    // The Grid tab's own keys landed.
    #expect(reread.grid.margin == 12)
    #expect(reread.displayGrids.count == 1)
    #expect(reread.displayGrids[0].preset == .wide)
}
