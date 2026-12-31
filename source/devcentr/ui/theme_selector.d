/// CSS-matched ecosystem Theme Selector widget (wrapping compound mode toggle,
/// AccentColorSelector with color wheel, and preset palettes).
module devcentr.ui.theme_selector;

import dew;
import dui.controls.pickers : AccentColorSelector, ColorPickerState;
import dui.controls.select : ButtonGroupCorners, CompoundModeToggle, CompoundToggleStyle, SegmentItem;
import dui.display.text : Label;
import dui.icons_lucide : lucideMoon, lucideSun, lucideMonitor;
import dui.layout.stack : SectionHeader;
import dui.theme : ChromaTarget, LabelStyle, ThemeTokens;
import dui.theme_paint : hintCustomPaint, hintSurface, SurfaceRole;

import devcentr.ui.theme : builtinThemePresets, ThemePresetInfo;
import devcentr.ui.theme_sync : ThemeSyncClient, ThemeSyncMode;

/// Options controlling how `ThemeSelector` presents global vs per-app controls.
struct ThemeSelectorOptions
{
    /// True in DevHome (master theme host); false in sibling apps (hides palette grid until opted in).
    bool showFullPaletteByDefault = false;
    /// Optional app-specific accent section label (defaults to "Accent Color").
    string accentLabel = "Accent Color";
    /// Corner variation for the System/Light/Dark compound button group.
    ButtonGroupCorners buttonGroupCorners = ButtonGroupCorners.roundedEnds;
    /// Width hint for wrapping button groups and preset columns.
    float maxWidth = 520f;
}

private ClickHandler makePresetClick(ThemeSyncClient client, bool isGlobal, bool isDark,
    string presetId, void delegate() @safe onChanged) @trusted
{
    return () @trusted {
        if (client !is null)
        {
            if (isGlobal)
            {
                if (isDark)
                    client.publishGlobalChange(client.store.global.mode, null, presetId);
                else
                    client.publishGlobalChange(client.store.global.mode, presetId, null);
            }
            else
            {
                client.setAppOverride(false,
                    isDark ? client.appOverride.lightThemeId : presetId,
                    isDark ? presetId : client.appOverride.darkThemeId,
                    client.appOverride.chroma);
            }
        }
        if (onChanged !is null)
            onChanged();
    };
}

private Widget swatchStrip(const ColorRgba[8] chips) @safe
{
    ColorRgba[8] copy = chips;
    return hintCustomPaint(
        Container().width(88).height(24).clipContent(true),
        (ref DisplayList list, const ref ThemeTokens, float x, float y, float w, float h) @safe
        {
            const float cw = w / 8.0f;
            foreach (i; 0 .. 8)
                list.fillRect(x + i * cw, y, cw + 0.5f, h, copy[i]);
            list.strokeRect(x, y, w, h, ColorRgba.rgba(128, 128, 138, 120), 1f, 4f);
        }
    );
}

private Widget presetColumn(string heading, bool isDark, string selectedId,
    ThemeSyncClient client, bool editGlobal, void delegate() @safe onChanged) @trusted
{
    Widget[] rows;
    rows ~= Label(heading, LabelStyle.headline);
    foreach (ref p; builtinThemePresets())
    {
        if (p.isDark != isDark)
            continue;
        const bool sel = p.id == selectedId;
        auto card = HStack(
            swatchStrip(p.swatches),
            VStack(
                Label(p.name, LabelStyle.body).margin(0),
                Label(p.blurb, LabelStyle.caption).wrap(true).margin(0)
            ).spacing(1).flexGrow(1).clipContent(true).alignItems(AlignItems.Stretch)
        ).spacing(10)
            .paddingXY(10, 8)
            .minHeight(48)
            .width(Length.percent(100))
            .clipContent(true)
            .alignItems(AlignItems.Center)
            .focusable(true)
            .touchFriendly(true)
            .cursor(CursorShape.Pointer)
            .onClick(makePresetClick(client, editGlobal, isDark, p.id, onChanged));
        rows ~= hintSurface(card, sel ? SurfaceRole.listRowSelected : SurfaceRole.card, true, 7f);
    }
    return VStack(rows).spacing(6).flexGrow(1).alignItems(AlignItems.Stretch);
}

/// Build the shared CSS-inspired Theme Selector card widget (`Themes`).
Widget ThemeSelectorCard(ThemeSyncClient client, ThemeSelectorOptions opts = ThemeSelectorOptions.init,
    void delegate() @safe onChanged = null) @trusted
{
    const curMode = client !is null ? client.store.global.mode : ThemeSyncMode.system;
    const bool followGlobal = client !is null ? client.appOverride.followGlobal : true;
    const bool showPalettes = opts.showFullPaletteByDefault || !followGlobal;

    const string activeLightId = followGlobal && client !is null
        ? client.store.global.lightThemeId
        : (client !is null ? client.appOverride.lightThemeId : "devcentr-default-light");
    const string activeDarkId = followGlobal && client !is null
        ? client.store.global.darkThemeId
        : (client !is null ? client.appOverride.darkThemeId : "devcentr-default-dark");

    static immutable ThemeSyncMode[3] modeValues = [
        ThemeSyncMode.system,
        ThemeSyncMode.light,
        ThemeSyncMode.dark,
    ];
    size_t activeModeIdx = 0;
    foreach (i, mv; modeValues)
        if (curMode == mv)
            activeModeIdx = i;

    SegmentItem[3] modeItems = [
        SegmentItem("System", lucideMonitor(), true),
        SegmentItem("Light", lucideSun(), true),
        SegmentItem("Dark", lucideMoon(), true),
    ];

    CompoundToggleStyle modeStyle;
    modeStyle.height = 32f;
    modeStyle.itemPaddingX = 12f;
    modeStyle.corners = opts.buttonGroupCorners;
    modeStyle.maxWidth = opts.maxWidth > 48f ? (opts.maxWidth - 28f) : 0f;
    modeStyle.accentActiveFill = false;
    modeStyle.showSelectedEdgeBar = true;

    Widget[] kids;
    kids ~= SectionHeader("Themes");

    // 3-way compound System | Light | Dark button group (with icons, dividers, inset edge-light, and wrapping)
    kids ~= CompoundModeToggle("theme-sync-mode", modeItems[], activeModeIdx, (size_t idx) @trusted {
        if (client !is null && idx < modeValues.length)
            client.publishGlobalChange(modeValues[idx]);
        if (onChanged !is null)
            onChanged();
    }, modeStyle);

    // Reusable Accent Color Selector with square swatches + Neutral + Custom color wheel
    if (client !is null)
    {
        if (client.accentPickerState is null)
            client.accentPickerState = new ColorPickerState();
        const bool chOn = client.appOverride.chroma.enabled;
        const ColorRgba chCol = client.appOverride.chroma.chroma;
        kids ~= VStack(
            Label(opts.accentLabel.length ? opts.accentLabel : "Accent Color", LabelStyle.headline),
            AccentColorSelector(chOn, chCol, client.accentPickerState, (bool nextOn, ColorRgba nextCol) @trusted {
                auto c = client.appOverride.chroma;
                c.enabled = nextOn;
                c.chroma = nextCol;
                if (c.targets == ChromaTarget.none)
                    c.targets = ChromaTarget.chromeOutline;
                if (c.strength <= 0.01f)
                    c.strength = 0.85f;
                client.setAppOverride(client.appOverride.followGlobal,
                    client.appOverride.lightThemeId, client.appOverride.darkThemeId, c);
                if (onChanged !is null)
                    onChanged();
            })
        ).spacing(4).width(Length.percent(100)).alignItems(AlignItems.Start);
    }

    // Sibling apps hide full color grid unless user opts into a custom theme.
    if (!opts.showFullPaletteByDefault && client !is null)
    {
        kids ~= HStack(
            CheckBox("Set a custom theme", !followGlobal)
                .marginTop(4f)
                .marginBottom(4f)
                .cursor(CursorShape.Pointer)
                .onClick(() @trusted {
                    client.setAppOverride(!followGlobal,
                        client.appOverride.lightThemeId, client.appOverride.darkThemeId, client.appOverride.chroma);
                    if (onChanged !is null) onChanged();
                })
        ).alignItems(AlignItems.Center);
    }

    if (showPalettes)
    {
        const bool editGlobal = opts.showFullPaletteByDefault;
        if (opts.maxWidth >= 500f)
        {
            kids ~= HStack(
                presetColumn("Light", false, activeLightId, client, editGlobal, onChanged),
                presetColumn("Dark", true, activeDarkId, client, editGlobal, onChanged)
            ).spacing(12).width(Length.percent(100)).alignItems(AlignItems.Start);
        }
        else
        {
            kids ~= presetColumn("Light", false, activeLightId, client, editGlobal, onChanged);
            kids ~= presetColumn("Dark", true, activeDarkId, client, editGlobal, onChanged);
        }
    }

    return hintSurface(
        VStack(kids).spacing(10).padding(14).marginTop(4f).marginBottom(4f)
            .width(Length.percent(100)).alignItems(AlignItems.Stretch),
        SurfaceRole.card, true, 10f);
}
