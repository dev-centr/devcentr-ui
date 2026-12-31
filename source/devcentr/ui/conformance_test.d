/// Headless `ui-check --profile dui` conformance audit for `devcentr-ui`.
/// Runs silently during `dub test`; writes JSON snapshots when `UI_CHECK_OUT_DIR` is set.
module devcentr.ui.conformance_test;

version (unittest):

import dew;
import dui;
import devcentr.ui;
import std.file : mkdirRecurse, write;
import std.format : format;
import std.json : parseJSON;
import std.path : buildPath;
import std.process : environment;

unittest
{
    static if (__traits(compiles, { import dui.conformance : exportThemeTokensSnapshotJson; }))
    {
        import dui.conformance : exportThemeTokensSnapshotJson, exportUiCheckSnapshotJson, UiCheckSnapshotOptions;

        const outDir = environment.get("UI_CHECK_OUT_DIR", "");
    if (outDir.length)
        mkdirRecurse(outDir);

    // 1. Token snapshots for every built-in theme preset.
    foreach (ref p; builtinThemePresets())
    {
        const mStr = p.isDark ? "dark" : "light";
        const snap = exportThemeTokensSnapshotJson(p.tokens, p.id, mStr, "preset-" ~ p.id);
        auto j = parseJSON(snap);
        assert(j["tokens"].array.length >= 15);
        if (outDir.length)
            write(buildPath(outDir, format("tokens-%s.json", p.id)), snap);
    }

    // 2. Luma + Chroma brand accents (teal & magenta) on default light & dark.
    foreach (brand; [tuple("teal", devCentrTeal), tuple("magenta", devCentrMagenta)])
    {
        foreach (modeEnum; [ThemeMode.light, ThemeMode.dark])
        {
            const mStr = modeEnum == ThemeMode.dark ? "dark" : "light";
            auto base = modeEnum == ThemeMode.dark ? Theme.dark().tokens : Theme.light().tokens;
            auto chroma = ChromaAccent(true, brand[1], ChromaTarget.chromeOutline, 0.85f);
            auto tinted = applyChromaAccent(base, chroma);
            const snap = exportThemeTokensSnapshotJson(tinted, "chroma-" ~ brand[0], mStr,
                format("chroma-%s-%s", brand[0], mStr));
            if (outDir.length)
                write(buildPath(outDir, format("tokens-chroma-%s-%s.json", brand[0], mStr)), snap);
        }
    }

    // 3. Full rendered DevCentr surfaces (sidebar expanded/collapsed, ThemeSelectorCard, OpenInUniConfigRow, LaunchOverlayWidget).
    if (outDir.length)
    {
        auto client = new ThemeSyncClient("conformance-test");
        foreach (vp; [[800, 600], [1280, 800]])
        {
            foreach (modeEnum; [ThemeMode.light, ThemeMode.dark])
            {
                const mStr = modeEnum == ThemeMode.dark ? "dark" : "light";
                foreach (showFull; [false, true])
                {
                    auto backend = new SoftwareBackend(vp[0], vp[1]);
                    DuiApp app;
                    app.theme.setMode(modeEnum, 0f);
                    app.init((ref UiBuilder ui) {
                        auto navItems = [
                            NavRow(lucideHouse(), "Home", true, null, "nav:home"),
                            NavRow(lucideFolder(), "Projects", false, null, "nav:projects"),
                            NavRow(lucideSettings(), "Diagnostics", false, null, "nav:diag"),
                        ];
                        auto side = DevCentrSidebar(navItems, null, false, 220f);
                        ThemeSelectorOptions opts;
                        opts.showFullPaletteByDefault = showFull;
                        opts.maxWidth = showFull ? 540f : 420f;
                        auto mainCol = VStack(
                            ThemeSelectorCard(client, opts),
                            OpenInUniConfigRow(lucideExternalLink(), null),
                        ).spacing(12).padding(16).width(Length.percent(100)).alignItems(AlignItems.Stretch);
                        auto mainScroll = ScrollView(mainCol).flexGrow(1).clipContent(true).alignItems(AlignItems.Stretch);
                        return HStack(side, mainScroll).width(Length.percent(100)).height(Length.percent(100))
                            .alignItems(AlignItems.Stretch);
                    }, backend);
                    app.dew.resize(vp[0], vp[1]);
                    app.frame();

                    UiCheckSnapshotOptions gOpts;
                    gOpts.page = format("devcentr-%s-%dx%d", showFull ? "full" : "sibling", vp[0], vp[1]);
                    gOpts.scheme = "devcentr-default";
                    gOpts.mode = mStr;
                    write(buildPath(outDir, format("shell-%s-%s-%dx%d.json",
                        showFull ? "full" : "sibling", mStr, vp[0], vp[1])),
                        exportUiCheckSnapshotJson(app, gOpts));
                }

                // Collapsed sidebar + LaunchOverlayWidget check.
                {
                    auto backend = new SoftwareBackend(vp[0], vp[1]);
                    DuiApp app;
                    app.theme.setMode(modeEnum, 0f);
                    LaunchOverlayState ov;
                    ov.active = true;
                    ov.manifest.appName = "Gent Mail";
                    ov.manifest.subtitle = "Opening agent inbox…";
                    ov.manifest.accent = devCentrMagenta;
                    app.init((ref UiBuilder ui) {
                        return LaunchOverlayWidget(ov, () @safe {});
                    }, backend);
                    app.dew.resize(vp[0], vp[1]);
                    app.frame();

                    UiCheckSnapshotOptions oOpts;
                    oOpts.page = format("devcentr-overlay-%dx%d", vp[0], vp[1]);
                    oOpts.scheme = "devcentr-default";
                    oOpts.mode = mStr;
                    write(buildPath(outDir, format("overlay-%s-%dx%d.json", mStr, vp[0], vp[1])),
                        exportUiCheckSnapshotJson(app, oOpts));
                }

                {
                    auto backend = new SoftwareBackend(vp[0], vp[1]);
                    DuiApp app;
                    app.theme.setMode(modeEnum, 0f);
                    app.init((ref UiBuilder ui) {
                        auto rail = VStack(
                            Spacer(),
                            DevCentrSidebarFooter(null, true, "nav:settings", true),
                        ).width(56).height(Length.percent(100)).paddingXY(4, 8).alignItems(AlignItems.Center);
                        auto body = VStack(Label("Workspace", LabelStyle.title2)).padding(20).flexGrow(1).alignItems(AlignItems.Start);
                        return HStack(rail, body).width(Length.percent(100)).height(Length.percent(100)).alignItems(AlignItems.Stretch);
                    }, backend);
                    app.dew.resize(vp[0], vp[1]);
                    app.frame();

                    UiCheckSnapshotOptions cOpts;
                    cOpts.page = format("devcentr-collapsed-%dx%d", vp[0], vp[1]);
                    cOpts.scheme = "devcentr-default";
                    cOpts.mode = mStr;
                    write(buildPath(outDir, format("collapsed-%s-%dx%d.json", mStr, vp[0], vp[1])),
                        exportUiCheckSnapshotJson(app, cOpts));
                }
            }
        }
    }
    }
}

import std.typecons : tuple;
