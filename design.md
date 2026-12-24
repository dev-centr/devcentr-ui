# DevCentr Design System

> **Paired files:** `design.md` and `design.cmk` are maintained in strict 1:1 parity.
> Whenever you edit this file, edit `design.cmk` in the same change (and vice versa).
> Last edited: `2026-12-23`.

## 1. Repository Architecture (No Fork of DUI)

- **`dlang-supplemental/dui`** is the general, org-agnostic D app-kit on top of `dew`.
  Universal primitives live in `dui`: zero-jitter `NavRow`, `CursorShape.Pointer` defaults,
  Luma+Chroma tinting (`ChromaTarget`, `ChromaAccent`, `applyChromaToLuma`, `hintChroma`),
  `ThemeController.setThemePair` / `setTokens`, and `systemPrefersDark()`.
- **`dev-centr/devcentr-ui`** is a thin layered DUB library depending on `dui ~>0.4.0`
  (never a fork of DUI). All DevCentr-specific design decisions, ecosystem theme sync,
  shared chrome, preloading, and launch overlays live here so upstream DUI fixes propagate
  automatically with zero fork-merge drift.

## 2. Information Architecture & Mental Model

- **Nested mental model, never a maze:** Funnel the user's attention from a calm top-level
  Home/sidebar into deeper views. Hide extraneous signals until needed.
- **Noun titles:** Use concise nouns (`Projects`, `Tools`, `Settings`, `Storage`), never
  imperative verbs (`Open Project Browser`, `Install via script` -> `Install`).
- **One canonical launcher per app:** Do not duplicate a standalone app as both a built-in
  view and an external tile. Example: DevCentr has **one** `Projects` app (`dev-centr/projects`),
  never both `Project Browser` and `Projects`.
- **Full-color square tiles:** Launcher cards keep a stable near-square aspect ratio and
  increase column count cleanly as viewport width grows without stretching cards.

## 3. Navigation, Cursors, and Zero-Jitter Layout

- Every interactive control (`StyledButton`, `VectorIconButton`, `IconLabelButton`, `Hyperlink`,
  `ClickRow`, `NavRow`, `SwitchControl`, `CheckBox`, `RadioButton`) sets `CursorShape.Pointer`
  when enabled.
- Left-sidebar items use `dui.NavRow`:
  - Constant height (`32px`), constant padding (`10px x 6px`), constant non-bold `LabelStyle.body`.
  - Selection is indicated by background fill + a 3px inset left accent pill inside the row rect,
    never by toggling bold/font-size or growing borders.
  - Clicking any sidebar item produces **0.0px** horizontal and vertical shift.
- **D `foreach` closure rule:** Always construct button/row click handlers via a factory helper
  (`makeXxxClick(...)`) outside the `foreach` body so captured indices and specs never alias the
  last iteration.

## 4. Settings & UniConfig Placement

| Surface | Rule |
| --- | --- |
| Main left sidebar | **Settings** pinned at **bottom-left** (`DevCentrSidebarFooter`). |
| Main top-right bar | **Never** place a duplicate Settings cog icon in the top-right bar. |
| Main left sidebar | **Never** place a direct `UniConfig` link in the main application sidebar. |
| Inside Settings | Pin **Open in UniConfig…** (`OpenInUniConfigRow`) inside the app's Settings view. |
| Settings content | Always include standardized 3-card **Updates & Diagnostics** (`app-essentials`) and **What's new** changelog. |

## 5. Frame-Synced Ecosystem Theme System

- **Default:** Every DevCentr app defaults to **System** Light/Dark mode and reads both
  `%LOCALAPPDATA%\DevCentr\theme-sync.kdl` and live shared memory (`Local\DevCentr.ThemeSync.v1`)
  on first boot.
- **Preserved base theme:** DevHome's existing Light/Dark appearance is exported unchanged as
  `devcentr-default-light` and `devcentr-default-dark`.
- **Single-scheme presets (from `@devcentr/theme-engine`):** `paper`, `oled`, `day`, `dusk`,
  `leather-light`/`leather-dark`, `pastels-light`/`pastels-dark`.
- **CSS-matched `ThemeSelector`:** Uses icons + labels (`Monitor` System, `Sun` Light, `Moon` Dark),
  never bare `"Light"`/`"Dark"` text buttons.
- **Per-app override:** Sibling apps hide the full palette grid behind `"Use a separate theme for
  this app"`. Even when an app chooses its own preset or chroma accent, **Light/Dark mode stays
  frame-synced** with the ecosystem.
- **True frame-synchronized flip:** Changing mode/theme writes `Local\DevCentr.ThemeSync.v1`
  (atomic seqlock with `applyAtQpc = now + 35ms`), broadcasts `DevCentr.ThemeSync.v1`, waits to
  `applyAtQpc`, calls `dwmapi.dll!DwmFlush()`, and swaps tokens synchronously so every running
  DevCentr app flips on the exact same VBlank frame.

## 6. Luma + Chroma Targeted Accents

- Controls keep a clean monochrome luma hierarchy (e.g., dark interior, medium-light border,
  medium-light text in dark mode).
- Apps may apply a brand chroma tint (`ChromaAccent`) onto targeted semantic slots (`border`,
  `text`, `fill`, `focusRing`, `selection`, `icon`, `badge`) via `applyChromaToLuma`, preserving
  contrast hierarchy in both light and dark modes.
- Example: **Gent Mail** applies `devCentrMagenta` (`#E0249A`) to `ChromaTarget.chromeOutline`
  (`border | text | focusRing | icon`).

## 7. Cross-App Launch Speed, Preload Broker, and Loading Overlays

Windows demand-pages PE binaries (`SEC_IMAGE`, 4 KB pages) — it does **not** eagerly read an
entire `.exe` into RAM before `main()`. Actual cold-launch latency comes from `CreateProcessW` /
AV inspection, eager static DLL loading (`DllMain` chains for `vello_bridge.dll`, DX12/wgpu,
`sqlite3.dll`), D `rt_init`, and GPU swapchain/data init before first paint.

### Three-Tier Ecosystem Solution

1. **Tier 0 — OS standby page-cache warming (`warmBinaryCacheAsync`):** Reads the first 8 MiB of
   directly linked executables/DLLs sequentially on a low-priority background thread (0 MB private RAM).
2. **Tier 1 — Opt-in warm-skeleton broker (`--preload-skeleton`):** Optional lazy warm-hidden
   skeleton processes (capped at 2 concurrent slots, depth-1 linked apps) woken over a named pipe.
3. **Tier 2 — Instant in-caller `LaunchOverlay`:** Every app ships `assets/loading/splash.kdl`:

```kdl
splash {
    name "DevCentr Home"
    subtitle "Opening workspace…"
    accent "#0F766E"
    style "orbital"
}
```

The calling app renders the target's overlay immediately while passing
`--devcentr-ready-event=Local\DevCentr.Ready.<id>`. The target calls
`signalAppReadyFromArgs(args)` immediately after its first painted frame so the overlay dismisses
at the exact moment the new window appears.

### Standalone "Small Chunk First" Native Loader Architecture

For standalone cold launches (like GIMP/Word/Chrome/Firefox) without waiting for heavy DLLs:
ship a tiny `<100 KB` pure-Win32 entry `.exe` with **zero** heavy static imports that shows a
GDI/D2D splash in `<15 ms`, then loads `app-core.dll` (D runtime + `vello_bridge.dll` + UI) via
`/DELAYLOAD` or a worker-thread `LoadLibraryW`, handing over the existing `HWND` seamlessly.
