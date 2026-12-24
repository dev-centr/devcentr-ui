/// CSS-matched ecosystem Theme Selector widget (mode icons + labels, swatch presets,
/// and per-app override toggle keeping Light/Dark frame-synced).
module devcentr.ui.theme_selector;

import dew;
import dui.controls.button : StyledButton;
import dui.display.badge : Badge, BadgeVariant;
import dui.display.text : Label, VectorIcon;
import dui.icons_lucide : lucideMoon, lucideSun, lucideMonitor;
import dui.theme : ButtonVariant, ChromaAccent, LabelStyle, ThemeTokens;
import dui.theme_paint : hintCustomPaint, hintSurface, SurfaceRole;

import devcentr.ui.theme : builtinThemePresets, ThemePresetInfo;
import devcentr.ui.theme_sync : ThemeSyncClient, ThemeSyncMode;

/// Options controlling how `ThemeSelector` presents global vs per-app controls.
struct ThemeSelectorOptions
{
    /// True in DevHome (master theme host); false in sibling apps (hides palette grid until opted in).
    bool showFullPaletteByDefault = false;
    /// Optional app-specific chroma toggle label (e.g. "Magenta accent chrome").
    string chromaToggleLabel;
    /// Width hint for layout wrapping.
    float maxWidth = 520f;
}

private ClickHandler makeModeClick(ThemeSyncClient client, ThemeSyncMode mode, void delegate() @safe onChanged) @trusted
{
    return () @trusted {
        if (client !is null)
            client.publishGlobalChange(mode);
        if (onChanged !is null)
            onChanged();
    };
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

private Widget modePill(const(IconGlyph)* icon, const(char)[] label, bool selected, ClickHandler onClick) @trusted
{
    auto row = HStack(
        VectorIcon(icon, 15),
        Label(label, LabelStyle.body)
    ).spacing(6)
        .paddingXY(12, 6)
        .height(32)
        .alignItems(AlignItems.Center)
        .focusable(true)
        .touchFriendly(true)
        .cursor(CursorShape.Pointer)
        .onClick(onClick);
    return hintSurface(row, selected ? SurfaceRole.listRowSelected : SurfaceRole.tabInactive, true, 7f);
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
                Label(p.name, LabelStyle.body),
                Label(p.blurb, LabelStyle.caption).wrap(true)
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

/// Build the shared CSS-inspired Theme Selector card widget.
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

    Widget[] kids;
    kids ~= HStack(
        Label("Theme & Sync", LabelStyle.title3).flexGrow(1),
        Badge(followGlobal ? "Frame-synced" : "Per-app theme", followGlobal ? BadgeVariant.accent : BadgeVariant.outline)
    ).spacing(8).width(Length.percent(100)).alignItems(AlignItems.Center);

    kids ~= Label(
        opts.showFullPaletteByDefault
            ? "Changes broadcast simultaneously to every running DevCentr app on the same display frame."
            : "Light/Dark mode follows DevCentr Home automatically and flips simultaneously across apps.",
        LabelStyle.secondary).wrap(true);

    // Icon + label mode pills (matching CSS theme selector: Monitor/Sun/Moon)
    kids ~= HStack(
        modePill(lucideMonitor(), "System", curMode == ThemeSyncMode.system, makeModeClick(client, ThemeSyncMode.system, onChanged)),
        modePill(lucideSun(), "Light", curMode == ThemeSyncMode.light, makeModeClick(client, ThemeSyncMode.light, onChanged)),
        modePill(lucideMoon(), "Dark", curMode == ThemeSyncMode.dark, makeModeClick(client, ThemeSyncMode.dark, onChanged))
    ).spacing(8).alignItems(AlignItems.Center);

    // Optional per-app chroma accent toggle (e.g., Gent Mail Magenta)
    if (opts.chromaToggleLabel.length && client !is null)
    {
        const bool chOn = client.appOverride.chroma.enabled;
        kids ~= CheckBox(opts.chromaToggleLabel, chOn)
            .cursor(CursorShape.Pointer)
            .onClick(() @trusted {
                auto c = client.appOverride.chroma;
                c.enabled = !chOn;
                client.setAppOverride(client.appOverride.followGlobal,
                    client.appOverride.lightThemeId, client.appOverride.darkThemeId, c);
                if (onChanged !is null) onChanged();
            });
    }

    // Sibling apps hide full color grid unless user opts into a separate per-app theme.
    if (!opts.showFullPaletteByDefault && client !is null)
    {
        kids ~= CheckBox("Use a separate theme for this app (Light/Dark stays synced)", !followGlobal)
            .cursor(CursorShape.Pointer)
            .onClick(() @trusted {
                client.setAppOverride(!followGlobal,
                    client.appOverride.lightThemeId, client.appOverride.darkThemeId, client.appOverride.chroma);
                if (onChanged !is null) onChanged();
            });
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
        VStack(kids).spacing(10).padding(14).width(Length.percent(100)).alignItems(AlignItems.Stretch),
        SurfaceRole.card, true, 10f);
}
