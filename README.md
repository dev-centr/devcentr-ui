# devcentr-ui

Layered DevCentr Design System library built **on top of** [`dlang-supplemental/dui`](https://github.com/dlang-supplemental/dui) (not a fork).

## What Lives Here

- **`devcentr.ui.theme`**: DevHome's exact default Light/Dark tokens (`devcentr-default-light` / `devcentr-default-dark`), ported `@devcentr/theme-engine` presets (`leather`, `paper`, `oled`, `day`, `dusk`, `pastels`), and app chroma accents (`devCentrMagenta`).
- **`devcentr.ui.theme_sync`**: Ecosystem-wide frame-synced theme bus (`%LOCALAPPDATA%\DevCentr\theme-sync.kdl` + Win32 shared memory `Local\DevCentr.ThemeSync.v1` + QPC `applyAtQpc` + `DwmFlush()`). Supports System/Light/Dark defaults and per-app theme/chroma overrides that still subscribe to the global Light/Dark toggle.
- **`devcentr.ui.theme_selector`**: CSS-matched theme selector widget (Monitor/Sun/Moon icons + labels, preset swatch cards, per-app override toggle).
- **`devcentr.ui.shell`**: Standardized DevCentr sidebar & chrome (`DevCentrSidebar`, `DevCentrSidebarFooter` with bottom-left Settings only, `OpenInUniConfigRow` inside Settings).
- **`devcentr.ui.preload`**: Tier 0 OS page-cache warming (`PrefetchVirtualMemory` / sequential scan) + Tier 1 opt-in `--preload-skeleton` broker + `signalAppReadyFromArgs`.
- **`devcentr.ui.launch_overlay`**: Instant in-caller launch animation overlay reading target app `assets/loading/splash.kdl` until the target signals ready.
- **`design.md` & `design.cmk`**: Canonical DevCentr Design System specifications (always kept in sync).
