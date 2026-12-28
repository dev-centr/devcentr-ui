/// Standardized DevCentr application shell chrome (bottom-left Settings, no sidebar UniConfig).
module devcentr.ui.shell;

import dew;
import dui.controls.button : VectorIconButton;
import dui.icons_lucide : lucideExternalLink, lucideSettings;
import dui.layout.stack : Separator;
import dui.navigation.sidebar : NavRow;
import dui.theme : ButtonVariant;
import dui.theme_paint : SurfaceRole, hintHoverFlyout, hintSurface;

/// Pinned bottom-left Settings footer row shared across all DevCentr apps.
/// Never places UniConfig in the main application sidebar.
/// When `collapsed` is true, renders a centered icon button compatible with `CollapsibleSidebar`.
Widget DevCentrSidebarFooter(ClickHandler onOpenSettings, bool settingsSelected = false,
    string focusKeyStr = "nav:settings", bool collapsed = false) @trusted
{
    if (collapsed)
    {
        auto btn = VectorIconButton(lucideSettings(), onOpenSettings,
            ButtonVariant.plain, false, 38, 18,
            settingsSelected ? SurfaceRole.listRowSelected : SurfaceRole.listRow,
            "Settings")
            .focusKey(focusKeyStr);
        btn = hintHoverFlyout(btn, "item:__settings__", false, "Settings");
        return VStack(
            Separator(),
            HStack(btn).width(Length.percent(100)).justifyContent(JustifyContent.Center)
        ).spacing(4).paddingXY(0, 0).width(Length.percent(100)).alignItems(AlignItems.Stretch);
    }
    return VStack(
        Separator(),
        NavRow(lucideSettings(), "Settings", settingsSelected, onOpenSettings, focusKeyStr)
    ).spacing(4).paddingXY(10, 0).width(Length.percent(100)).alignItems(AlignItems.Stretch);
}

/// Pinned link inside an app's Settings screen that opens the configuration in UniConfig.
Widget OpenInUniConfigRow(const(IconGlyph)* uniConfigGlyph, ClickHandler onOpen,
    const(char)[] label = "Open in UniConfig…",
    string focusKeyStr = "settings:open-uniconfig") @trusted
{
    return NavRow(uniConfigGlyph, label, false, onOpen, focusKeyStr, lucideExternalLink());
}

/// Standardized DevCentr sidebar combining a scrollable navigation list and pinned bottom-left Settings.
Widget DevCentrSidebar(Widget[] navItems, ClickHandler onOpenSettings,
    bool settingsSelected = false, float sidebarWidth = 220f,
    Widget extraTop = Widget.init) @trusted
{
    auto navList = VStack(navItems)
        .spacing(3)
        .paddingXY(10, 4)
        .width(Length.percent(100))
        .alignItems(AlignItems.Stretch);
    auto navScroll = ScrollView(navList)
        .clipContent(true)
        .flexGrow(1)
        .width(Length.percent(100))
        .alignItems(AlignItems.Start);

    Widget[] kids;
    if (extraTop.id.valid)
        kids ~= extraTop;
    kids ~= navScroll;
    kids ~= DevCentrSidebarFooter(onOpenSettings, settingsSelected);

    return hintSurface(
        VStack(kids)
            .spacing(4)
            .paddingXY(0, 8)
            .width(sidebarWidth)
            .height(Length.percent(100))
            .clipContent(true)
            .alignItems(AlignItems.Stretch),
        SurfaceRole.sidebar
    );
}
