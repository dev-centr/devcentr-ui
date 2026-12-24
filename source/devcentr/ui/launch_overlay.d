/// Instant in-caller launch overlay sourced from the target app's `assets/loading/splash.kdl`.
module devcentr.ui.launch_overlay;

import std.file : exists, readText;
import std.math : cos, sin, PI;
import std.path : buildPath, dirName;
import std.string : strip;

import dew;
import dui.color : tryParseHexColor;
import dui.controls.button : StyledButton;
import dui.display.text : Label, VectorIcon;
import dui.theme : ButtonVariant, LabelStyle, ThemeTokens;
import dui.theme_paint : hintCustomPaint, hintSurface, SurfaceRole;
import kdl.parse : kdlParse = parseKdl;

import devcentr.ui.preload : ReadyEventToken;
import devcentr.ui.theme : devCentrTeal;

version (Windows)
    private extern (Windows) ulong GetTickCount64() nothrow @nogc;

/// Target app's declarative loading metadata stored at `<app>/assets/loading/splash.kdl`.
struct SplashManifest
{
    string appName;
    string subtitle = "Starting workspace…";
    ColorRgba accent = devCentrTeal;
    string style = "orbital";
}

SplashManifest parseSplashManifest(string kdlText, string fallbackName) @trusted
{
    SplashManifest m;
    m.appName = fallbackName;
    if (!kdlText.strip.length)
        return m;
    try
    {
        auto doc = kdlParse(kdlText);
        foreach (node; doc.nodes)
        {
            if (node.name != "splash")
                continue;
            foreach (ch; node.children)
            {
                if (ch.name == "name" && ch.arguments.length)
                    m.appName = ch.arguments[0].asString;
                else if (ch.name == "subtitle" && ch.arguments.length)
                    m.subtitle = ch.arguments[0].asString;
                else if (ch.name == "style" && ch.arguments.length)
                    m.style = ch.arguments[0].asString;
                else if (ch.name == "accent" && ch.arguments.length)
                {
                    ColorRgba col;
                    if (tryParseHexColor(ch.arguments[0].asString, col))
                        m.accent = col;
                }
            }
        }
    }
    catch (Exception)
    {
    }
    return m;
}

/// Probe `<exeDir>/assets/loading/splash.kdl` (and parent dev checkout `assets/loading/splash.kdl`).
SplashManifest loadSplashManifestForExe(string exePath, string fallbackName) @trusted
{
    if (exePath.length)
    {
        const dir = dirName(exePath);
        foreach (cand; [
            buildPath(dir, "assets", "loading", "splash.kdl"),
            buildPath(dir, "..", "assets", "loading", "splash.kdl"),
        ])
        {
            if (exists(cand))
            {
                try
                    return parseSplashManifest(readText(cand), fallbackName);
                catch (Exception) {}
            }
        }
    }
    SplashManifest m;
    m.appName = fallbackName;
    return m;
}

/// Live state driving the caller's instant launch animation overlay.
struct LaunchOverlayState
{
    bool active;
    SplashManifest manifest;
    const(IconGlyph)* icon;
    ReadyEventToken readyToken;
    ulong startMs;
    ulong timeoutMs = 8000;

    void begin(SplashManifest m, const(IconGlyph)* ic, ReadyEventToken tok) @trusted nothrow
    {
        dismiss();
        active = true;
        manifest = m;
        icon = ic;
        readyToken = tok;
        version (Windows)
            startMs = GetTickCount64();
        else
            startMs = 0;
    }

    /// Returns true if overlay is still active; auto-dismisses when target signals ready or times out.
    bool poll() @trusted nothrow
    {
        if (!active)
            return false;
        if (readyToken.isSignaled())
        {
            dismiss();
            return false;
        }
        version (Windows)
        {
            if (GetTickCount64() - startMs >= timeoutMs)
            {
                dismiss();
                return false;
            }
        }
        return true;
    }

    float elapsedSeconds() const @trusted nothrow
    {
        version (Windows)
            return cast(float)(GetTickCount64() - startMs) / 1000.0f;
        else
            return 0f;
    }

    void dismiss() @trusted nothrow
    {
        active = false;
        readyToken.close();
    }
}

/// Centered translucent backdrop + pulsing orbital spinner overlay shown over the calling app.
Widget LaunchOverlayWidget(const ref LaunchOverlayState st, ClickHandler onDismiss = null) @trusted
{
    const float t = st.elapsedSeconds();
    const ColorRgba acc = st.manifest.accent;

    auto ring = hintCustomPaint(
        Container().width(64).height(64),
        (ref DisplayList list, const ref ThemeTokens, float x, float y, float w, float h) @safe
        {
            const float cx = x + w * 0.5f;
            const float cy = y + h * 0.5f;
            const float r = 26f;
            list.strokeRect(cx - r, cy - r, r * 2f, r * 2f, ColorRgba(acc.r, acc.g, acc.b, 55), 2.5f, r);
            // Orbiting bright dots
            foreach (i; 0 .. 4)
            {
                const float ang = t * 4.2f + i * 0.42f;
                const float dx = cx + cos(ang) * r;
                const float dy = cy + sin(ang) * r;
                const ubyte a = cast(ubyte)(255 - i * 52);
                const float dr = 3.8f - i * 0.45f;
                list.fillRoundedRect(dx - dr, dy - dr, dr * 2f, dr * 2f, dr, ColorRgba(acc.r, acc.g, acc.b, a));
            }
        }
    );

    Widget[] cardKids = [ring];
    if (st.icon !is null)
        cardKids ~= VectorIcon(st.icon, 28);
    cardKids ~= Label("Launching " ~ st.manifest.appName ~ "…", LabelStyle.title3);
    cardKids ~= Label(st.manifest.subtitle, LabelStyle.secondary);
    if (onDismiss !is null)
        cardKids ~= StyledButton("Dismiss", ButtonVariant.plain, onDismiss);

    auto card = hintSurface(
        VStack(cardKids)
            .spacing(10)
            .padding(24)
            .width(300)
            .alignItems(AlignItems.Center),
        SurfaceRole.dialogSurface, true, 12f);

    return hintSurface(
        VStack(card)
            .width(Length.percent(100))
            .height(Length.percent(100))
            .alignItems(AlignItems.Center)
            .justifyContent(JustifyContent.Center),
        SurfaceRole.dialogBackdrop, false, 0f);
}

unittest
{
    const txt = "splash {\n  name \"Gent Mail\"\n  subtitle \"Opening agent inbox…\"\n  accent \"#E0249A\"\n  style \"orbital\"\n}\n";
    const m = parseSplashManifest(txt, "Fallback");
    assert(m.appName == "Gent Mail");
    assert(m.subtitle == "Opening agent inbox…");
    assert(m.accent == ColorRgba.rgb(224, 36, 154));
}
