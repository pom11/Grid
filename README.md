<p align="center">
  <img src="assets/icon.png" width="128" height="128" alt="Grid icon">
</p>

<h1 align="center">Grid</h1>

<p align="center">
  <a href="https://github.com/pom11/Grid"><img src="https://img.shields.io/badge/macOS-14.0%2B-blue?logo=apple&logoColor=white" alt="macOS"></a>
  <a href="https://github.com/pom11/Grid"><img src="https://img.shields.io/badge/tested-macOS%20Tahoe-brightgreen?logo=apple&logoColor=white" alt="Tested on Tahoe"></a>
  <a href="https://github.com/pom11/Grid"><img src="https://img.shields.io/badge/Swift-5.9-orange?logo=swift&logoColor=white" alt="Swift"></a>
  <a href="LICENSE"><img src="https://img.shields.io/github/license/pom11/Grid" alt="License"></a>
  <a href="https://github.com/pom11/homebrew-tap"><img src="https://img.shields.io/badge/homebrew-pom11%2Ftap-yellow?logo=homebrew" alt="Homebrew"></a>
</p>

A keyboard-driven macOS menu bar app that snaps windows to zones, cycles keyboard focus between windows, moves windows across displays, and shows system stats in the menu bar — for keyboard-first users.

<p align="center">
  <img src="assets/menubar.png" width="720" alt="Menu bar with system stats">
</p>

## Screenshots

<p align="center">
  <img src="assets/settings-grid.png" width="540" alt="Grid tab: zone list with thumbnails, shortcut fields and margin stepper">
</p>

<p align="center">
  <img src="assets/settings-monitor.png" width="540" alt="Monitor tab: 5 menu bar styles, metric toggles, font size">
</p>

## Features

- **Window snapping** — snap any window to predefined zones with keyboard shortcuts
- **Keyboard focus** — cycle focus between windows with hotkeys
- **Multi-display** — move windows between displays with hotkeys
- **Ultra-fine grid** — 32x18 grid, drag-to-select zone boundaries
- **System monitor** — CPU, GPU, RAM, disk, network stats in the menu bar
- **Temperature sensors** — CPU and GPU temps via SMC
- **5 menu bar styles** — Sparklines, Numbers, Dot Matrix, Minimal, Two-Row
- **Heat colors** — values change from white to yellow to orange to red based on load
- **Per-display grids** — a different grid preset per display, vertical option
- **Configurable margins** — adjustable gaps between windows and screen edges
- **Launch at login** — native macOS login item support
- **JSON config** — settings in `~/.config/grid/config.json`

## Install

### Homebrew (recommended)

```sh
brew install --cask pom11/tap/grid
```

Signed with Developer ID and notarized. Installs to `/Applications`.

### From source

```sh
git clone https://github.com/pom11/Grid.git && cd Grid && make install
```

Requires **full Xcode**, not just Command Line Tools — the build compiles `Assets.xcassets` with `actool`, which is absent from CLT. `make install` builds release, assembles `Grid.app`, ad-hoc codesigns it (`codesign --sign -`) and copies it to `/Applications`.

### Requirements

- macOS 14.0+
- Accessibility permission for window management: System Settings → Privacy & Security → Accessibility → enable Grid

## First use

1. Grant Accessibility permission, then restart Grid.
2. Focus a window and press ⌥⌘↩ to maximize it; other defaults are in the tables below, the menu bar icon shows system stats.

## Default Shortcuts

### Zone Shortcuts

| Zone | Shortcut |
|------|----------|
| Maximize | ⌥⌘↩ |
| Left / Right | ⌥⌘← / ⌥⌘→ |
| Top / Bottom | ⌥⌘↑ / ⌥⌘↓ |
| Top Left / Top Right | ⌥⌘; / ⌥⌘' |
| Bottom Left / Bottom Right | ⌥⌘, / ⌥⌘/ |
| Left / Center / Right Third | ⌥⌘Q / ⌥⌘W / ⌥⌘E |
| Left / Center / Right Two Thirds | ⌥⌘A / ⌥⌘S / ⌥⌘D |

### Global Hotkeys

| Action | Shortcut |
|--------|----------|
| Focus next window | ⌃⌥→ |
| Focus previous window | ⌃⌥← |
| Move to next display | ⌃⌥⌘→ |
| Move to previous display | ⌃⌥⌘← |

## Settings — four tabs

- **Monitor** — style picker (5 styles), per-metric toggles, font size 8–14, update interval 1/2/3/5 s
- **Grid** — zone list with thumbnails, per-display preset picker + Vertical toggle, global margin stepper, drag-to-select zone editor on the 32x18 grid
- **Hotkeys** — four recorder fields; warns on a collision inside Grid
- **About** — launch-at-login toggle, version, Updates section ("Check for updates on launch" toggle + "Check Now" button)

## Config

`~/.config/grid/config.json`, picked up at next launch. Every key with its default:

| Key | Default | Notes |
|-----|---------|-------|
| `grid.columns` | `32` | hand-edited values are clamped to 1…64 (named in the log) |
| `grid.rows` | `18` | hand-edited values are clamped to 1…64 (named in the log) |
| `grid.margin` | `6` | global; applies to every display |
| `grid.preset` | `"standard"` | |
| `grid.vertical` | `false` | |
| `displayGrids` | `[]` | array of `{ displayIndex, preset, vertical }` — per-display grid override; margin always comes from `grid.margin` |
| `hotkeys.focusNext` / `focusPrevious` | `124` / `6144`, `123` / `6144` | keyCode / modifiers, raw Carbon numbers; prefer recording them in the Hotkeys tab |
| `hotkeys.moveNextDisplay` / `movePrevDisplay` | `124` / `6400`, `123` / `6400` | |
| `monitor.showStats` | `true` | |
| `monitor.style` | `"dotMatrix"` | valid: `sparklines`, `cleanNumbers`, `dotMatrix`, `minimal`, `twoRow` |
| `monitor.refreshInterval` | `2` | seconds, minimum 1 — a smaller or negative value is clamped up to 1 and reported in the log |
| `monitor.fontSize` | `10` | UI range 8–14 |
| `monitor.showCPU`, `showGPU`, `showRAM`, `showDisk`, `showSensors`, `showNetwork` | `true` | one key each |

Zones are stored separately in `~/.config/grid/zones.json`. Edit zones in the Grid tab rather than by hand. When a display's grid changes size (a preset switch there), that display's zones are rescaled to the new grid and saved, so they keep covering the same part of the screen instead of snapping to wrong rects.

> **Hand-editing notes.** A wrong value resets only its own key to the default (named once in the log); every other value is kept. A file that cannot be parsed at all — `config.json` or `zones.json` — is not written over at start: Grid uses defaults for that run and leaves your file untouched, so fix the file and relaunch. If you change a setting in the app before that, your unreadable file is kept next to the new one as `config.json.broken` or `zones.json.broken`. A missing file is still seeded with defaults on first run. If Grid cannot write a settings file at all (permissions, blocked folder), it now says so: an alert names the file and the reason and states that the change is live until Grid quits. A failed write never leaves a half-written file — the existing one stays byte-for-byte intact and a retry after fixing the cause writes normally. Each settings writer saves only the keys it owns (Grid tab → `grid`/`displayGrids`, monitor menu → `monitor`, hotkey recorder → `hotkeys`), re-reading the file at save time, so changing one section can never roll back another.

## Update

```sh
brew upgrade --cask pom11/tap/grid
```

Or use the About tab: "Check Now", or leave "Check for updates on launch" enabled (default).

## Release (maintainers)

1. Bump `CFBundleShortVersionString` in `Sources/Info.plist`, commit.
2. Annotated tag `vX.Y.Z`.
3. `make build`.
4. Developer ID sign, notarize, staple.
5. GitHub release with `Grid.dmg` asset; update the homebrew cask version + sha256.

## Known limits

- Presets (saved multi-window layouts) are not built.
- If you click "Later" on the Accessibility prompt, there is no re-prompt until relaunch — window hotkeys do nothing until granted.
- Manual config edits are type-checked per key (a wrong type falls back to that key's default). `grid.columns`/`rows` are clamped to 1…64 at load (an out-of-range value is clamped and named once in the log — it can no longer turn zone rects into infinities). `monitor.fontSize` is not range-checked. `monitor.refreshInterval` is clamped to the 1 s minimum.
- If a system read fails, the affected item shows `--` (no value) instead of a frozen or zero number; it returns once a read succeeds again. Disk is the deliberate exception: it keeps the last good value between its slow refreshes.
- Two running instances are not prevented — run exactly one.
- Temperature sensors need SMC access; when unavailable the columns simply disappear.

## Development

Built with Swift and SwiftUI. Requires full Xcode. No external SwiftPM dependencies — the build works offline.

```sh
swift build
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test   # 121 tests, Swift Testing
make build   # assembles ./build/Grid.app
make run     # launches it
```

CI (GitHub Actions, `macos-latest`) builds and tests on push to `main` and on pull requests.

## Deeper docs

- `docs/research/net-64bit-counters/` — kernel network-counter layout research + probe
- `FINDINGS_hotkeys_screensharing.md` — hotkey/screensharing diagnostics notes

## Support the project

| Currency | Address |
|----------|---------|
| **ETH** | `0x77B5C61EBd7933DC20F37fDf6D4A7725C4872703` |
| **BTC** | `bc1qxl2p5u3kmyyftrtysd2lgcs2hfth0epfdsu7ug` |
| **BNB** | `0x77B5C61EBd7933DC20F37fDf6D4A7725C4872703` |

## License

MIT
