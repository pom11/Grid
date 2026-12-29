import Testing
import Foundation
@testable import Grid

@Test func saveAndLoadZones() throws {
    let tmpDir = FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
    let file = tmpDir.appendingPathComponent("zones.json")

    let store = ZoneStore(fileURL: file)
    let zone = Zone(
        id: UUID(),
        name: "Browser",
        gridSelection: GridRect(x: 0, y: 0, width: 12, height: 8),
        hotkey: nil,
        displayIndex: nil
    )
    store.zones.append(zone)
    store.save()

    let store2 = ZoneStore(fileURL: file)
    store2.load()
    #expect(store2.zones.count == 1)
    #expect(store2.zones[0].name == "Browser")

    try FileManager.default.removeItem(at: tmpDir)
}

// A corrupt zones.json must be KEPT — defaults stay in memory only.
// On origin/main the decode failure was answered with defaults + save(),
// replacing the user's zone file with the 15 defaults.
@Test func corruptZonesFileIsKept() throws {
    let tmpDir = FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
    let file = tmpDir.appendingPathComponent("zones.json")
    let raw = "not json at all ]["
    try raw.write(to: file, atomically: true, encoding: .utf8)

    let store = ZoneStore(fileURL: file)
    store.load()
    #expect(store.zones.count == 15)  // defaults, this run only
    #expect(try Data(contentsOf: file) == Data(raw.utf8))  // user's file kept

    try FileManager.default.removeItem(at: tmpDir)
}

@Test func truncatedZonesFileIsKept() throws {
    let tmpDir = FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
    let file = tmpDir.appendingPathComponent("zones.json")
    let raw = #"[{"name":"Browser""#  // cut off
    try raw.write(to: file, atomically: true, encoding: .utf8)

    let store = ZoneStore(fileURL: file)
    store.load()
    #expect(store.zones.count == 15)
    #expect(try Data(contentsOf: file) == Data(raw.utf8))

    try FileManager.default.removeItem(at: tmpDir)
}

@Test func missingFileLoadsDefaults() {
    let nonexistent = FileManager.default.temporaryDirectory
        .appendingPathComponent("nonexistent-\(UUID().uuidString)/zones.json")
    let store = ZoneStore(fileURL: nonexistent)
    store.load()
    // A missing zones file seeds the built-in default zone set (not empty)
    #expect(store.zones.count == 15)
    #expect(store.zones.first?.name == "Maximize")
}

@Test func addAndRemoveZone() throws {
    let tmpDir = FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
    let file = tmpDir.appendingPathComponent("zones.json")

    let store = ZoneStore(fileURL: file)
    let id = UUID()
    store.zones.append(Zone(
        id: id, name: "Test",
        gridSelection: GridRect(x: 0, y: 0, width: 6, height: 4),
        hotkey: nil, displayIndex: nil
    ))
    store.save()
    #expect(store.zones.count == 1)

    store.zones.removeAll { $0.id == id }
    store.save()

    let store2 = ZoneStore(fileURL: file)
    store2.load()
    #expect(store2.zones.isEmpty)

    try FileManager.default.removeItem(at: tmpDir)
}
