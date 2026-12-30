/// DevCentr theme preset catalog (DevHome default + `@devcentr/theme-engine` presets)
/// and brand chroma accents layered on top of DUI luma tokens.
module devcentr.ui.theme;

import dew : ColorRgba;
import dui.color : hslToRgb;
import dui.theme : applyChromaAccent, ChromaAccent, ChromaTarget, lerpColor, Theme, ThemeTokens;

/// Gent Mail signature chroma accent (applied selectively onto monochrome luma slots).
enum ColorRgba devCentrMagenta = ColorRgba.rgb(224, 36, 154);

/// DevCentr brand teal accent.
enum ColorRgba devCentrTeal = ColorRgba.rgb(15, 118, 110);

/// Default theme IDs preserving DevHome's existing appearance unchanged.
enum string defaultLightThemeId = "devcentr-default-light";
enum string defaultDarkThemeId  = "devcentr-default-dark";

/// Metadata + resolved DUI tokens for one selectable single-scheme theme preset.
struct ThemePresetInfo
{
    string id;
    string name;
    bool isDark;
    string blurb;
    ColorRgba[8] swatches;
    ThemeTokens tokens;
}

private ColorRgba hsl(float hDeg, float sPct, float lPct) @safe @nogc pure nothrow
{
    return hslToRgb(hDeg / 360.0f, sPct / 100.0f, lPct / 100.0f);
}

private ColorRgba[8] swatchesOf(const ref ThemeTokens t) @safe @nogc pure nothrow
{
    return [
        t.colors.windowBackground,
        t.colors.groupedBackground,
        t.colors.accent,
        t.colors.sidebarBackground,
        t.colors.toolbarBackground,
        t.colors.success,
        t.colors.destructive,
        t.colors.label,
    ];
}

private ThemeTokens buildFromEngine(
    ColorRgba s0, ColorRgba s1, ColorRgba s2, ColorRgba s3,
    ColorRgba borderSubtle, ColorRgba borderStrong,
    ColorRgba tb1, ColorRgba tb1Border,
    ColorRgba textPrimary, ColorRgba textMuted,
    ColorRgba copper, ColorRgba copperInk,
    ColorRgba link, ColorRgba shadow,
    ColorRgba statusRunning, ColorRgba statusPush, ColorRgba statusError,
    ColorRgba destructiveFg, bool isDark) @safe @nogc pure nothrow
{
    ThemeTokens t = isDark ? Theme.dark().tokens : Theme.light().tokens;
    t.colors.windowBackground = s0;
    t.colors.controlBackground = s1;
    t.colors.groupedBackground = s2;
    t.colors.sidebarBackground = s2;
    t.colors.toolbarBackground = tb1;
    t.colors.label = textPrimary;
    t.colors.secondaryLabel = textMuted;
    t.colors.tertiaryLabel = textMuted;
    t.colors.quaternaryLabel = borderStrong;
    t.colors.separator = borderSubtle;
    t.colors.accent = copper;
    t.colors.accentPressed = isDark ? ColorRgba.rgb(
        cast(ubyte)(copper.r * 0.88f),
        cast(ubyte)(copper.g * 0.88f),
        cast(ubyte)(copper.b * 0.88f)) : ColorRgba.rgb(
        cast(ubyte)(copper.r * 0.85f),
        cast(ubyte)(copper.g * 0.85f),
        cast(ubyte)(copper.b * 0.85f));
    t.colors.onAccent = copperInk;
    t.colors.controlBorder = borderSubtle;
    t.colors.focusRing = link;
    t.colors.destructive = statusError;
    t.colors.onDestructive = destructiveFg;
    t.colors.textFieldBackground = s1;
    t.colors.searchFieldBackground = s2;
    t.colors.selectedContentBackground = s3;
    t.colors.selectedText = textPrimary;
    t.colors.checkboxStroke = borderStrong;
    t.colors.checkboxFill = copper;
    t.colors.switchTrackOff = s3;
    t.colors.switchTrackOn = copper;
    t.colors.switchThumb = isDark ? s0 : s1;
    t.colors.cardBackground = s1;
    t.colors.cardBorder = borderSubtle;
    t.colors.popoverBackground = s1;
    t.colors.mutedBackground = s2;
    t.colors.hoverBackground = lerpColor(s2, s3, 0.72f);
    t.colors.pressedBackground = lerpColor(s3, textPrimary, isDark ? 0.10f : 0.08f);
    t.colors.disabledBackground = s2;
    t.colors.disabledLabel = borderStrong;
    t.colors.success = statusRunning;
    t.colors.warning = statusPush;
    t.colors.backdrop = ColorRgba(shadow.r, shadow.g, shadow.b, isDark ? 156 : 110);
    t.colors.link = link;
    t.colors.highlightTint = ColorRgba(link.r, link.g, link.b, isDark ? 38 : 28);
    t.colors.meterTrackBackground = s2;
    t.colors.meterTrackBorder = tb1Border;
    return t;
}

/// All built-in single-scheme DevCentr presets (DevHome default + `@devcentr/theme-engine`).
const(ThemePresetInfo)[] builtinThemePresets() @trusted
{
    static ThemePresetInfo[] cached;
    if (cached.length)
        return cached;

    const defL = Theme.light().tokens;
    const defD = Theme.dark().tokens;

    const leatherL = buildFromEngine(
        hsl(40, 33, 95), hsl(40, 40, 98.5f), hsl(38, 24, 91), hsl(36, 20, 86),
        hsl(35, 18, 84), hsl(32, 12, 54), hsl(36, 25, 89.5f), hsl(33, 18, 79),
        hsl(28, 18, 14), hsl(30, 10, 36), hsl(18, 62, 38), hsl(40, 40, 98.5f),
        hsl(16, 62, 33), hsl(28, 30, 20), hsl(168, 62, 24), hsl(34, 92, 28), hsl(4, 64, 39),
        hsl(40, 40, 98.5f), false);

    const leatherD = buildFromEngine(
        hsl(25, 12, 8), hsl(26, 11, 11.5f), hsl(26, 10, 16), hsl(27, 9, 20),
        hsl(27, 9, 21), hsl(28, 8, 44), hsl(26, 12, 14.5f), hsl(27, 10, 24),
        hsl(38, 25, 90), hsl(34, 10, 66), hsl(22, 72, 60), hsl(25, 30, 9),
        hsl(24, 82, 70), hsl(20, 40, 2), hsl(163, 48, 58), hsl(40, 88, 60), hsl(6, 78, 70),
        hsl(25, 30, 9), true);

    const paperL = buildFromEngine(
        hsl(0, 0, 100), hsl(0, 0, 100), hsl(0, 0, 96), hsl(0, 0, 92),
        hsl(0, 0, 90), hsl(0, 0, 45), hsl(0, 0, 96), hsl(0, 0, 88),
        hsl(0, 0, 9), hsl(0, 0, 32), hsl(0, 0, 9), hsl(0, 0, 98),
        hsl(0, 0, 24), hsl(0, 0, 20), hsl(164, 62, 24), hsl(36, 90, 28), hsl(2, 72, 40),
        hsl(0, 0, 98), false);

    const oledD = buildFromEngine(
        hsl(0, 0, 0), hsl(0, 0, 6.5f), hsl(0, 0, 10), hsl(0, 0, 14),
        hsl(0, 0, 16), hsl(0, 0, 46), hsl(0, 0, 8), hsl(0, 0, 18),
        hsl(0, 0, 98), hsl(0, 0, 68), hsl(0, 0, 98), hsl(0, 0, 7),
        hsl(0, 0, 90), hsl(0, 0, 0), hsl(152, 42, 64), hsl(38, 72, 64), hsl(2, 74, 72),
        hsl(0, 0, 8), true);

    const dayL = buildFromEngine(
        hsl(220, 8, 96), hsl(220, 10, 99), hsl(220, 8, 92), hsl(220, 7, 87),
        hsl(220, 6, 84), hsl(220, 5, 42), hsl(220, 8, 93), hsl(220, 6, 82),
        hsl(220, 10, 12), hsl(220, 6, 32), hsl(220, 10, 18), hsl(220, 8, 97),
        hsl(220, 10, 28), hsl(220, 8, 18), hsl(164, 62, 24), hsl(36, 90, 28), hsl(2, 72, 40),
        hsl(220, 8, 97), false);

    const duskD = buildFromEngine(
        hsl(220, 6, 10), hsl(220, 5, 13.5f), hsl(220, 5, 17), hsl(220, 4, 21),
        hsl(220, 4, 23), hsl(220, 4, 48), hsl(220, 5, 14), hsl(220, 4, 24),
        hsl(220, 8, 94), hsl(220, 5, 72), hsl(220, 6, 90), hsl(220, 8, 10),
        hsl(220, 8, 86), hsl(220, 10, 2), hsl(152, 42, 64), hsl(38, 72, 64), hsl(2, 74, 72),
        hsl(220, 8, 10), true);

    const pastelsL = buildFromEngine(
        hsl(268, 42, 96), hsl(270, 48, 99), hsl(250, 34, 92), hsl(250, 28, 86),
        hsl(260, 20, 82), hsl(262, 16, 42), hsl(268, 32, 93), hsl(268, 20, 80),
        hsl(262, 24, 16), hsl(262, 12, 32), hsl(262, 46, 40), hsl(270, 40, 98),
        hsl(262, 50, 34), hsl(262, 24, 28), hsl(164, 52, 26), hsl(36, 82, 30), hsl(350, 58, 38),
        hsl(270, 40, 98), false);

    const pastelsD = buildFromEngine(
        hsl(262, 22, 13), hsl(262, 18, 17), hsl(262, 16, 21), hsl(262, 14, 26),
        hsl(262, 12, 28), hsl(262, 10, 50), hsl(262, 16, 18), hsl(262, 12, 28),
        hsl(270, 32, 94), hsl(262, 14, 74), hsl(268, 52, 76), hsl(262, 28, 14),
        hsl(268, 58, 80), hsl(262, 30, 6), hsl(158, 40, 66), hsl(36, 70, 66), hsl(350, 62, 74),
        hsl(262, 24, 12), true);

    cached = [
        ThemePresetInfo(defaultLightThemeId, "DevCentr Default", false,
            "Clean alabaster surfaces used by DevHome.", swatchesOf(defL), defL),
        ThemePresetInfo("paper", "Paper", false,
            "Crisp white grayscale chrome.", swatchesOf(paperL), paperL),
        ThemePresetInfo("day", "Day", false,
            "Cool near-neutral off-white palette.", swatchesOf(dayL), dayL),
        ThemePresetInfo("leather-light", "Leather", false,
            "Warm parchment and copper tones.", swatchesOf(leatherL), leatherL),
        ThemePresetInfo("pastels-light", "Pastels", false,
            "Soft lilac, mint, and blush light ground.", swatchesOf(pastelsL), pastelsL),

        ThemePresetInfo(defaultDarkThemeId, "DevCentr Default", true,
            "Obsidian-charcoal studio palette used by DevHome.", swatchesOf(defD), defD),
        ThemePresetInfo("oled", "OLED", true,
            "True black grayscale chrome.", swatchesOf(oledD), oledD),
        ThemePresetInfo("dusk", "Dusk", true,
            "Lifted cool charcoal near-neutral dark.", swatchesOf(duskD), duskD),
        ThemePresetInfo("leather-dark", "Leather", true,
            "Warm walnut and copper tones.", swatchesOf(leatherD), leatherD),
        ThemePresetInfo("pastels-dark", "Pastels", true,
            "Soft lilac, mint, and blush dark ground.", swatchesOf(pastelsD), pastelsD),
    ];
    return cached;
}

/// Find a preset by ID (returns null if missing).
const(ThemePresetInfo)* findThemePreset(const(char)[] id) @trusted
{
    foreach (ref p; builtinThemePresets())
        if (p.id == id)
            return &p;
    return null;
}

/// Resolve tokens for `presetId` (falling back to DevHome's default for `isDark`)
/// and optionally layer a Luma+Chroma app accent on top.
ThemeTokens resolvePresetTokens(const(char)[] presetId, bool isDark,
    ChromaAccent appChroma = ChromaAccent.init) @trusted
{
    const p = findThemePreset(presetId);
    ThemeTokens base;
    if (p !is null && p.isDark == isDark)
        base = p.tokens;
    else
        base = isDark ? Theme.dark().tokens : Theme.light().tokens;

    if (appChroma.enabled)
        return applyChromaAccent(base, appChroma);
    return base;
}

/// Convenience preset for Gent Mail's signature Magenta chrome outline accent.
ChromaAccent gentMailMagentaAccent(bool enabled = true, float strength = 0.85f) @safe @nogc pure nothrow
{
    return ChromaAccent(enabled, devCentrMagenta, ChromaTarget.chromeOutline, strength);
}

/// Convenience preset for DevHome's experimental DevCentr brand teal accent.
ChromaAccent devCentrTealAccent(bool enabled = true, float strength = 0.85f) @safe @nogc pure nothrow
{
    return ChromaAccent(enabled, devCentrTeal, ChromaTarget.chromeOutline, strength);
}

unittest
{
    const defL = resolvePresetTokens(defaultLightThemeId, false);
    assert(defL.colors.windowBackground == Theme.light().tokens.colors.windowBackground);
    const defD = resolvePresetTokens(defaultDarkThemeId, true);
    assert(defD.colors.windowBackground == Theme.dark().tokens.colors.windowBackground);
    assert(builtinThemePresets().length == 10);

    const gm = resolvePresetTokens(defaultDarkThemeId, true, gentMailMagentaAccent(true));
    assert(gm.chroma.enabled);
    assert(gm.colors.controlBorder.r > gm.colors.controlBorder.g);
    assert(gm.colors.windowBackground == defD.colors.windowBackground);

    foreach (ref preset; builtinThemePresets())
    {
        assert(preset.tokens.colors.hoverBackground != preset.tokens.colors.sidebarBackground,
            "Preset hoverBackground must differ from sidebarBackground: " ~ preset.id);
        assert(preset.tokens.colors.hoverBackground != preset.tokens.colors.toolbarBackground,
            "Preset hoverBackground must differ from toolbarBackground: " ~ preset.id);
    }
}
