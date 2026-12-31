import Testing
import Foundation
@testable import Grid

// Finding 25: every step of save(to:) was try?/silent-return, so a save
// that failed midway updated the UI, persisted NOTHING, and said nothing —
// after the next relaunch every recent edit was simply gone. save(to:)
// now throws, and the user-triggered save sites surface it to the user
// (UserError.couldNotSave); an atomic write means the old file survives.

private func makeTempDir(_ name: String) throws -> URL {
    let dir = FileManager.default.temporaryDirectory
        .appendingPathComponent("grid-save-\(name)-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    return dir
}

@Test func saveThrowsWhenAFolderInThePathIsActuallyAFile() throws {
    let dir = try makeTempDir("blocked")
    defer { try? FileManager.default.removeItem(at: dir) }
    let blocker = dir.appendingPathComponent("blocked")
    try Data("not a folder".utf8).write(to: blocker)
    let url = blocker.appendingPathComponent("config.json")   // parent cannot exist
    #expect(throws: (any Error).self) {
        try AppConfig().save(to: url)
    }
}

@Test func failedSaveLeavesTheExistingFileIntact() throws {
    let dir = try makeTempDir("readonly")
    defer {
        try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: dir.path)
        try? FileManager.default.removeItem(at: dir)
    }
    let url = dir.appendingPathComponent("config.json")
    try AppConfig().save(to: url)
    let before = try Data(contentsOf: url)

    // An atomic replace needs write permission on the containing folder.
    // Drop it and a save must fail...
    try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: dir.path)
    var edited = AppConfig()
    edited.grid.margin = 12
    #expect(throws: (any Error).self) {
        try edited.save(to: url)
    }

    // ...the file on disk must still be byte-for-byte the OLD complete file...
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: dir.path)
    let after = try Data(contentsOf: url)
    #expect(after == before)

    // ...and once the cause is fixed, a retry must actually write.
    #expect(throws: Never.self) {
        try edited.save(to: url)
    }
    #expect(try Data(contentsOf: url) != before)
}
