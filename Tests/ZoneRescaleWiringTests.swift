import Testing
import Foundation
@testable import Grid

// Finding 10: rescaleZones existed but had zero callers, so switching a
// display's preset (32 -> 42 columns) left its zones sized in the OLD
// grid's cell units -- every snap landed on a wrong rect, silently.
// It now takes a forDisplay filter and GridTab calls it when a
// display's effective grid changes.

@Test func rescaleZonesOnlyTouchesTheGivenDisplay() throws {
    let file = FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString)
        .appendingPathComponent("zones.json")
    let store = ZoneStore(fileURL: file)   // fresh path: no on-disk zones yet
    store.zones = [
        Zone(id: UUID(), name: "D0 Left",
             gridSelection: GridRect(x: 0, y: 0, width: 32, height: 9),
             hotkey: nil, displayIndex: 0),
        Zone(id: UUID(), name: "D1 Left",
             gridSelection: GridRect(x: 0, y: 0, width: 32, height: 9),
             hotkey: nil, displayIndex: 1),
        Zone(id: UUID(), name: "Current",
             gridSelection: GridRect(x: 0, y: 0, width: 32, height: 9),
             hotkey: nil, displayIndex: nil),
    ]

    store.rescaleZones(from: GridConfig(columns: 32, rows: 18),
                       to: GridConfig(columns: 42, rows: 18),
                       forDisplay: 0)

    // Only display 0's zone followed the new column count.
    #expect(store.zones[0].gridSelection.width == 42)
    // The other display and the global-grid zone keep the old units.
    #expect(store.zones[1].gridSelection.width == 32)
    #expect(store.zones[2].gridSelection.width == 32)

    // The rescale is persisted, not just in memory.
    let reload = ZoneStore(fileURL: file)
    reload.load()
    #expect(reload.zones.count == 3)
    #expect(reload.zones.first { $0.name == "D0 Left" }?.gridSelection.width == 42)
    #expect(reload.zones.first { $0.name == "D1 Left" }?.gridSelection.width == 32)

    // Same-dimension "change" moves nothing and rewrites nothing.
    let before = try Data(contentsOf: file)
    store.rescaleZones(from: GridConfig(columns: 42, rows: 18),
                       to: GridConfig(columns: 42, rows: 18),
                       forDisplay: 0)
    #expect(try Data(contentsOf: file) == before)
}
