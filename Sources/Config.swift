import Foundation
import os.log

private let configLog = Logger(subsystem: "ro.pom.grid", category: "config")

extension KeyedDecodingContainer {
    /// Decode one key, defaulting ONLY this key when it is missing or its
    /// value is invalid. A plain `try decodeIfPresent(...) ?? default` looks
    /// equivalent but throws on a wrong-typed or unknown-enum-raw value, and
    /// one throw fails the whole struct — which reset every setting and
    /// rewrote the user's file. The offending key is named in the log.
    func decodedOrDefault<T: Decodable>(
        _ type: T.Type, forKey key: Key, orDefault fallback: T
    ) -> T {
        do {
            if let value = try decodeIfPresent(type, forKey: key) {
                return value
            }
        } catch {
            configLog.error(
                "Invalid value for '\(key.stringValue, privacy: .public)' (\(error.localizedDescription, privacy: .public)) — using its default")
        }
        return fallback
    }

    /// Optional variant: an explicit JSON null means the user's intent
    /// ("this hotkey is disabled") and stays nil; only a missing or
    /// invalid value falls back to the default.
    func decodedOptionalOrDefault<T: Decodable>(
        _ type: T.Type, forKey key: Key, orDefault fallback: T?
    ) -> T? {
        do {
            guard try contains(key) else { return fallback }
            return try decodeIfPresent(type, forKey: key)
        } catch {
            configLog.error(
                "Invalid value for '\(key.stringValue, privacy: .public)' (\(error.localizedDescription, privacy: .public)) — using its default")
            return fallback
        }
    }
}

/// A settings file that could not be read stays on disk, but the first change
/// made in the settings window saves on top of it. Before that save, the
/// unreadable file is moved aside as `<name>.broken`, so nothing the user
/// typed is lost. A readable file is left alone.
enum BrokenFile {
    static func keepAside<T: Decodable>(_ url: URL, as type: T.Type) {
        let fm = FileManager.default
        guard fm.fileExists(atPath: url.path) else { return }
        if let data = try? Data(contentsOf: url),
           (try? JSONDecoder().decode(type, from: data)) != nil { return }
        let aside = url.appendingPathExtension("broken")
        try? fm.removeItem(at: aside)
        do {
            try fm.moveItem(at: url, to: aside)
            configLog.error(
                "'\(url.lastPathComponent, privacy: .public)' was unreadable and is being replaced — old file kept as '\(aside.lastPathComponent, privacy: .public)'")
        } catch {
            configLog.error(
                "Cannot keep the unreadable '\(url.lastPathComponent, privacy: .public)' aside (\(error.localizedDescription, privacy: .public))")
        }
    }
}

struct AppConfig: Codable, Equatable {
    var grid: GridConfig = .default
    var displayGrids: [DisplayGridConfig] = []
    var monitor = MonitorSettings()
    var hotkeys = HotkeySettings()

    struct DisplayGridConfig: Codable, Equatable {
        var displayIndex: Int
        var preset: GridPreset = .standard
        var vertical: Bool = false

        var gridConfig: GridConfig {
            var config = GridConfig(preset: preset, vertical: vertical)
            config.applyPreset()
            return config
        }
    }

    func gridConfig(for displayIndex: Int) -> GridConfig {
        var config: GridConfig
        if let dg = displayGrids.first(where: { $0.displayIndex == displayIndex }) {
            config = dg.gridConfig
        } else {
            config = grid
        }
        config.margin = grid.margin  // margin is global
        return config
    }

    struct MonitorSettings: Codable, Equatable {
        var showStats: Bool = true
        var style: MenuBarStyle = .dotMatrix
        var refreshInterval: TimeInterval = 2.0
        var showCPU: Bool = true
        var showGPU: Bool = true
        var showRAM: Bool = true
        var showDisk: Bool = true
        var showSensors: Bool = true
        var showNetwork: Bool = true
        var fontSize: CGFloat = 10

        init(showStats: Bool = true, style: MenuBarStyle = .dotMatrix,
             refreshInterval: TimeInterval = 2.0,
             showCPU: Bool = true, showGPU: Bool = true, showRAM: Bool = true,
             showDisk: Bool = true, showSensors: Bool = true, showNetwork: Bool = true,
             fontSize: CGFloat = 10) {
            self.showStats = showStats
            self.style = style
            self.refreshInterval = refreshInterval
            self.showCPU = showCPU
            self.showGPU = showGPU
            self.showRAM = showRAM
            self.showDisk = showDisk
            self.showSensors = showSensors
            self.showNetwork = showNetwork
            self.fontSize = fontSize
        }

        /// Smallest accepted refresh interval in seconds. StatsEngine
        /// divides its 30 s disk cycle by this value, so 0 or a negative
        /// value would crash the app at start (`UInt(30.0 / 0.0)` traps).
        /// The UI only offers 1/2/3/5 s; this floor guards hand-edited
        /// config.json files — smaller values are clamped up to 1 s.
        static let minimumRefreshInterval: TimeInterval = 1.0

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            showStats = c.decodedOrDefault(Bool.self, forKey: .showStats, orDefault: true)
            style = c.decodedOrDefault(MenuBarStyle.self, forKey: .style, orDefault: .dotMatrix)
            let interval = c.decodedOrDefault(TimeInterval.self, forKey: .refreshInterval, orDefault: 2.0)
            if interval < Self.minimumRefreshInterval {
                configLog.error(
                    "refreshInterval \(interval, privacy: .public)s is below the \(Self.minimumRefreshInterval, privacy: .public)s minimum — clamped")
                refreshInterval = Self.minimumRefreshInterval
            } else {
                refreshInterval = interval
            }
            showCPU = c.decodedOrDefault(Bool.self, forKey: .showCPU, orDefault: true)
            showGPU = c.decodedOrDefault(Bool.self, forKey: .showGPU, orDefault: true)
            showRAM = c.decodedOrDefault(Bool.self, forKey: .showRAM, orDefault: true)
            showDisk = c.decodedOrDefault(Bool.self, forKey: .showDisk, orDefault: true)
            showSensors = c.decodedOrDefault(Bool.self, forKey: .showSensors, orDefault: true)
            showNetwork = c.decodedOrDefault(Bool.self, forKey: .showNetwork, orDefault: true)
            fontSize = c.decodedOrDefault(CGFloat.self, forKey: .fontSize, orDefault: 10)
        }
    }

    struct HotkeySettings: Codable, Equatable {
        // ⌃⌥→ / ⌃⌥←
        var focusNext: KeyCombo? = KeyCombo(keyCode: 0x7C, modifiers: 0x1800)
        var focusPrevious: KeyCombo? = KeyCombo(keyCode: 0x7B, modifiers: 0x1800)
        // ⌃⌥⌘→ / ⌃⌥⌘←
        var moveNextDisplay: KeyCombo? = KeyCombo(keyCode: 0x7C, modifiers: 0x1900)
        var movePrevDisplay: KeyCombo? = KeyCombo(keyCode: 0x7B, modifiers: 0x1900)

        init() {}

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            focusNext = c.decodedOptionalOrDefault(
                KeyCombo.self, forKey: .focusNext,
                orDefault: KeyCombo(keyCode: 0x7C, modifiers: 0x1800))
            focusPrevious = c.decodedOptionalOrDefault(
                KeyCombo.self, forKey: .focusPrevious,
                orDefault: KeyCombo(keyCode: 0x7B, modifiers: 0x1800))
            moveNextDisplay = c.decodedOptionalOrDefault(
                KeyCombo.self, forKey: .moveNextDisplay,
                orDefault: KeyCombo(keyCode: 0x7C, modifiers: 0x1900))
            movePrevDisplay = c.decodedOptionalOrDefault(
                KeyCombo.self, forKey: .movePrevDisplay,
                orDefault: KeyCombo(keyCode: 0x7B, modifiers: 0x1900))
        }
    }

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        grid = c.decodedOrDefault(GridConfig.self, forKey: .grid, orDefault: .default)
        displayGrids = c.decodedOrDefault([DisplayGridConfig].self, forKey: .displayGrids, orDefault: [])
        monitor = c.decodedOrDefault(MonitorSettings.self, forKey: .monitor, orDefault: MonitorSettings())
        hotkeys = c.decodedOrDefault(HotkeySettings.self, forKey: .hotkeys, orDefault: HotkeySettings())
    }

    // MARK: - Persistence

    static let fileURL: URL = {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".config/grid/config.json")
    }()

    static func load() -> AppConfig {
        load(from: fileURL)
    }

    /// Read the config at an explicit path. load() = load(from: fileURL);
    /// the path is a parameter so tests never touch the real
    /// ~/.config/grid/config.json.
    ///
    /// A broken file is NEVER written over. First run (no file) seeds
    /// defaults as before; once a file exists, a read or whole-file
    /// decode failure means defaults for this run IN MEMORY, one log line
    /// naming the problem, and the user's file left byte-for-byte
    /// untouched — overwriting was data loss on a manual-edit mistake
    /// (one bad value used to reset every setting via the old
    /// whole-struct throw).
    static func load(from url: URL) -> AppConfig {
        guard FileManager.default.fileExists(atPath: url.path) else {
            let config = AppConfig()
            do {
                try config.save(to: url)
            } catch {
                configLog.error(
                    "Cannot seed '\(url.lastPathComponent, privacy: .public)' (\(error.localizedDescription, privacy: .public)) — settings cannot persist until this is fixed")
                UserError.couldNotSave(url, error)
            }
            return config
        }
        do {
            let data = try Data(contentsOf: url)
            return try JSONDecoder().decode(AppConfig.self, from: data)
        } catch {
            configLog.error(
                "Cannot read config '\(url.lastPathComponent, privacy: .public)' (\(error.localizedDescription, privacy: .public)) — using defaults in memory; file left untouched")
            return AppConfig()
        }
    }

    func save() throws {
        try save(to: Self.fileURL)
    }

    /// Write self to url. Every step used to be `try?` (encode failure
    /// was a silent `return`), so a save that failed midway updated the UI
    /// and persisted NOTHING — after the next relaunch recent edits were
    /// simply gone, with no message. Failures now throw, and every
    /// user-triggered save site must surface them (UserError.couldNotSave).
    /// The write is `.atomic`, so a thrown error always leaves on disk
    /// exactly the previous complete file — never a half-written one.
    func save(to url: URL) throws {
        let dir = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(self)
        BrokenFile.keepAside(url, as: AppConfig.self)
        try data.write(to: url, options: .atomic)
    }
}

extension AppConfig {
    /// Read-modify-write save for the two keys the Grid tab owns
    /// (grid, displayGrids). GridTab caches a whole config while the
    /// window is open; saving that copy whole used to silently REVERT
    /// whatever a concurrent writer had since saved to another section
    /// (monitor menu, hotkeys) back to the cached state. The other
    /// writers already read fresh and write only their own keys —
    /// this is the same rule for the last writer that broke it: the
    /// config is re-read from disk at save time, only grid and
    /// displayGrids are taken from `edited`, everything else keeps the
    /// latest on-disk value.
    static func saveGridFields(from edited: AppConfig, to url: URL) throws {
        var fresh = load(from: url)
        fresh.grid = edited.grid
        fresh.displayGrids = edited.displayGrids
        try fresh.save(to: url)
    }
}
