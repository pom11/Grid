import Testing
import Foundation
@testable import Grid

// Finding 9: a hand-edited grid.columns/rows of 0 divided the screen frame
// at GridRect.toScreenRect — every zone's window rect became an infinite
// float (CGFloat divide-by-zero does not trap), silently. Dimensions are
// now clamped to 1...64 at decode, the same guard refreshInterval got.

private func decodeGrid(_ json: String) throws -> GridConfig {
    try JSONDecoder().decode(GridConfig.self, from: Data(json.utf8))
}

@Test func zeroColumnsAndRows_clampToOne() throws {
    let grid = try decodeGrid(#"{"columns":0,"rows":0}"#)
    #expect(grid.columns == 1)
    #expect(grid.rows == 1)
}

@Test func negativeAndHugeDimensions_clampToRange() throws {
    let grid = try decodeGrid(#"{"columns":-5,"rows":100000}"#)
    #expect(grid.columns == 1)
    #expect(grid.rows == 64)
}

@Test func inRangeDimensions_areKept() throws {
    let grid = try decodeGrid(#"{"columns":42,"rows":10,"vertical":true}"#)
    #expect(grid.columns == 42)   // in range -> untouched
    #expect(grid.rows == 10)
    #expect(grid.vertical == true)
}

@Test func clampedGrid_yieldsFiniteScreenRects() throws {
    // The harm itself: with the old unclamped decode, cellW/cellH were
    // width/0 = +inf and every snapped window got an infinite rect.
    let grid = try decodeGrid(#"{"columns":0,"rows":0}"#)
    let rect = GridRect(x: 0, y: 0, width: 1, height: 1).toScreenRect(
        in: CGRect(x: 0, y: 0, width: 1920, height: 1080),
        config: grid,
        mainDisplayHeight: 1080
    )
    #expect(rect.width.isFinite && rect.height.isFinite &&
            rect.origin.x.isFinite && rect.origin.y.isFinite)
    #expect(rect.width > 0 && rect.height > 0)
}

@Test func clampedInsideAppConfig_too() throws {
    // The clamp must apply through the nested AppConfig -> grid decode as
    // well, which is how the app actually reads config.json.
    let config = try JSONDecoder().decode(
        AppConfig.self, from: Data(#"{"grid":{"columns":0},"monitor":{"showDisk":false}}"#.utf8))
    #expect(config.grid.columns == 1)
    #expect(config.grid.rows == 18)             // untouched sibling
    #expect(config.monitor.showDisk == false)   // other section untouched
}
