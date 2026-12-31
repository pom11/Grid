import Foundation
import AppKit
import CoreGraphics
import os.log

private let log = Logger(subsystem: "ro.pom.grid", category: "zone")

struct Zone: Codable, Identifiable, Equatable {
    var id: UUID
    var name: String
    var gridSelection: GridRect
    var hotkey: KeyCombo?
    var displayIndex: Int?
}

struct GridRect: Codable, Equatable {
    var x: Int
    var y: Int
    var width: Int
    var height: Int

    func isValid(in config: GridConfig) -> Bool {
        width > 0 && height > 0 &&
        x >= 0 && y >= 0 &&
        x + width <= config.columns &&
        y + height <= config.rows
    }

    /// Convert grid coordinates to screen CGRect in AX coordinates (top-left origin).
    /// Convenience overload: resolves the main-display height from AppKit.
    func toScreenRect(in screenFrame: CGRect, config: GridConfig) -> CGRect {
        let mainHeight = NSScreen.screens.first?.frame.height ?? screenFrame.height
        return toScreenRect(in: screenFrame, config: config, mainDisplayHeight: mainHeight)
    }

    /// Pure geometry (host-independent, testable): converts Cocoa visibleFrame
    /// (bottom-left origin, global Cocoa coords) to an AX/Quartz rect (top-left
    /// origin of the MAIN display, y down). `mainDisplayHeight` is the FULL
    /// frame height of the main display — AppKit's `NSScreen.screens.first` is
    /// guaranteed to be it (Cocoa global origin (0,0) = bottom-left of main).
    /// Using the target screen's own height instead misplaces windows on any
    /// display whose height differs from the main one by (H_target - H_main) —
    /// e.g. a laptop (982) with a taller external (1200) snapped windows ~218pt
    /// too low (v1.1.5 regression, fixed in v1.1.6).
    func toScreenRect(in screenFrame: CGRect, config: GridConfig, mainDisplayHeight: CGFloat) -> CGRect {
        // Convert visibleFrame to AX coords
        let axVisibleY = mainDisplayHeight - screenFrame.origin.y - screenFrame.height

        let cellW = screenFrame.width / CGFloat(config.columns)
        let cellH = screenFrame.height / CGFloat(config.rows)

        // Grid y=0 is top row, which maps to small AX y values
        var rect = CGRect(
            x: screenFrame.origin.x + CGFloat(x) * cellW,
            y: axVisibleY + CGFloat(y) * cellH,
            width: CGFloat(width) * cellW,
            height: CGFloat(height) * cellH
        )

        // Screen edges get full margin, inner edges get half (so two adjacent = full)
        let m = config.margin
        let insetLeft: CGFloat = x == 0 ? m : m / 2
        let insetRight: CGFloat = (x + width) == config.columns ? m : m / 2
        let insetTop: CGFloat = y == 0 ? m : m / 2
        let insetBottom: CGFloat = (y + height) == config.rows ? m : m / 2
        rect.origin.x += insetLeft
        rect.origin.y += insetTop
        rect.size.width -= insetLeft + insetRight
        rect.size.height -= insetTop + insetBottom

        return rect
    }
}

enum GridPreset: String, Codable, CaseIterable {
    case standard
    case wide
    case ultrawide
    case superultrawide

    var label: String {
        switch self {
        case .standard: "Standard (16:9)"
        case .wide: "Wide (21:9)"
        case .ultrawide: "Ultrawide (32:9)"
        case .superultrawide: "Super Ultrawide (32:10)"
        }
    }

    var columns: Int {
        switch self {
        case .standard: 32
        case .wide: 42
        case .ultrawide: 48
        case .superultrawide: 56
        }
    }

    var rows: Int { 18 }

    /// Match a preset from columns/rows, or nil if custom
    static func matching(columns: Int, rows: Int) -> GridPreset? {
        allCases.first { ($0.columns == columns && $0.rows == rows) ||
                         ($0.columns == rows && $0.rows == columns) }
    }
}

struct GridConfig: Codable, Equatable, Hashable {
    var columns: Int = 32
    var rows: Int = 18
    var margin: CGFloat = 6
    var preset: GridPreset = .standard
    var vertical: Bool = false

    static let `default` = GridConfig()

    /// Accepted range for a hand-edited config.json. `toScreenRect` divides
    /// the screen frame by these two numbers: 0 turned every zone's window
    /// rect into an infinite float (no divide trap for CGFloat, no message),
    /// a negative flipped zones off-screen, and a huge value collapsed the
    /// cells to zero width. The upper bound covers every preset (max 56
    /// columns) with room to spare.
    static let minimumDimension = 1
    static let maximumDimension = 64

    init(columns: Int = 32, rows: Int = 18, margin: CGFloat = 6,
         preset: GridPreset = .standard, vertical: Bool = false) {
        self.columns = columns
        self.rows = rows
        self.margin = margin
        self.preset = preset
        self.vertical = vertical
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        // Per-key fallback: one wrong value resets only its own key
        // (see KeyedDecodingContainer.decodedOrDefault in Config.swift).
        // Dimensions are additionally range-clamped — see minimumDimension.
        columns = Self.clamped(c.decodedOrDefault(Int.self, forKey: .columns, orDefault: 32), key: "columns")
        rows = Self.clamped(c.decodedOrDefault(Int.self, forKey: .rows, orDefault: 18), key: "rows")
        margin = c.decodedOrDefault(CGFloat.self, forKey: .margin, orDefault: 6)
        preset = c.decodedOrDefault(GridPreset.self, forKey: .preset, orDefault: GridPreset.matching(columns: columns, rows: rows) ?? .standard)
        vertical = c.decodedOrDefault(Bool.self, forKey: .vertical, orDefault: false)
    }

    /// Clamp one decoded dimension to minimumDimension...maximumDimension,
    /// naming the offender once in the log.
    static func clamped(_ value: Int, key: String) -> Int {
        let bounded = min(max(value, minimumDimension), maximumDimension)
        if bounded != value {
            log.error(
                "\(key, privacy: .public) \(value, privacy: .public) is outside \(minimumDimension)...\(maximumDimension) — clamped to \(bounded, privacy: .public)")
        }
        return bounded
    }

    /// Apply preset dimensions, respecting vertical toggle
    mutating func applyPreset() {
        if vertical {
            columns = preset.rows
            rows = preset.columns
        } else {
            columns = preset.columns
            rows = preset.rows
        }
    }

    /// Swap columns/rows for portrait displays
    var portrait: GridConfig {
        GridConfig(columns: rows, rows: columns, margin: margin, preset: preset, vertical: vertical)
    }
}
