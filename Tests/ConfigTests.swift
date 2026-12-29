import Testing
import Foundation
@testable import Grid

// Decoding rules: one wrong value in config.json falls back to the default
// of THAT key only; every other value — same section or another — is kept.
// On origin/main a single bad value throws for the whole struct, which in
// load() means defaults + save() over the user's file.

private func decodeConfig(_ json: String) throws -> AppConfig {
    try JSONDecoder().decode(AppConfig.self, from: Data(json.utf8))
}

@Test func badStyleKeepsOtherMonitorValues() throws {
    let config = try decodeConfig(
        """
        {"monitor":{"style":"fancy","showCPU":false,"refreshInterval":5}}
        """
    )
    #expect(config.monitor.style == .dotMatrix)     // unknown raw -> its own default
    #expect(config.monitor.showCPU == false)        // sibling kept
    #expect(config.monitor.refreshInterval == 5.0)  // sibling kept
}

@Test func wrongTypeValueUsesOnlyThatKeysDefault() throws {
    let config = try decodeConfig(
        """
        {"monitor":{"showCPU":"yes","showGPU":true,"fontSize":"big"}}
        """
    )
    #expect(config.monitor.showCPU == true)   // wrong type -> default
    #expect(config.monitor.showGPU == true)   // sibling kept
    #expect(config.monitor.fontSize == 10)    // wrong type -> default
}

@Test func badGridValueKeepsMonitorSection() throws {
    let config = try decodeConfig(
        """
        {"grid":{"margin":"thin","columns":24},"monitor":{"showDisk":false}}
        """
    )
    #expect(config.grid.margin == 6)           // bad key -> its default
    #expect(config.grid.columns == 24)         // sibling in the same section kept
    #expect(config.monitor.showDisk == false)  // other section untouched
}

@Test func badHotkeyFallsBackToItsOwnDefault() throws {
    let config = try decodeConfig(
        """
        {"hotkeys":{"focusNext":{"keyCode":"arrow","modifiers":6144},
                    "focusPrevious":{"keyCode":6144,"modifiers":6144}},
         "monitor":{"showStats":false}}
        """
    )
    #expect(config.hotkeys.focusNext == KeyCombo(keyCode: 0x7C, modifiers: 0x1800)) // default combo
    #expect(config.hotkeys.focusPrevious == KeyCombo(keyCode: 6144, modifiers: 6144)) // kept
    #expect(config.monitor.showStats == false)
}

// A refreshInterval below 1 s made StatsEngine divide by it:
// UInt(30.0 / 0.0) = UInt(inf) traps at startup. The value must be
// clamped up to the documented minimum (1 s) at decode time.
@Test func refreshIntervalClampedToMinimum() throws {
    for raw in ["0", "-5", "0.25"] {
        let config = try decodeConfig(#"{"monitor":{"refreshInterval":\#(raw)}}"#)
        #expect(config.monitor.refreshInterval >= 1.0)
    }
    let config = try decodeConfig(#"{"monitor":{"refreshInterval":3}}"#)
    #expect(config.monitor.refreshInterval == 3.0)  // a valid value is untouched
}

// Regression guard: a fully valid config decodes exactly as documented.
@Test func validConfigDecodesEveryValue() throws {
    let config = try decodeConfig(
        """
        {"grid":{"columns":24,"rows":13,"margin":4,"vertical":true},
         "monitor":{"showStats":false,"style":"sparklines","refreshInterval":5,
                    "showCPU":false,"showGPU":false,"showRAM":false,
                    "showDisk":false,"showSensors":false,"showNetwork":false,
                    "fontSize":12},
         "hotkeys":{"focusNext":null}}
        """
    )
    #expect(config.grid.columns == 24)
    #expect(config.grid.rows == 13)
    #expect(config.grid.margin == 4)
    #expect(config.grid.vertical == true)
    #expect(config.monitor.showStats == false)
    #expect(config.monitor.style == .sparklines)
    #expect(config.monitor.refreshInterval == 5.0)
    #expect(config.monitor.showCPU == false)
    #expect(config.monitor.showGPU == false)
    #expect(config.monitor.showRAM == false)
    #expect(config.monitor.showDisk == false)
    #expect(config.monitor.showSensors == false)
    #expect(config.monitor.showNetwork == false)
    #expect(config.monitor.fontSize == 12)
    #expect(config.hotkeys.focusNext == nil)
}
