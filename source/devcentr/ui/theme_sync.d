/// Ecosystem-wide staggered theme bus for DevCentr apps.
///
/// Stores persistent preferences in `%LOCALAPPDATA%\DevCentr\theme-sync.kdl` and
/// broadcasts live theme flips across all running DevCentr apps via a named Win32
/// shared-memory seqlock (`Local\DevCentr.ThemeSync.v1`). Window transitions are
/// coordinated sequentially through `dui.window.theme_queue.ThemeTransitionCoordinator`
/// so the foreground window updates immediately while other visible windows show a
/// cheap translucent curtain and transition one at a time without DWM frame drops.
module devcentr.ui.theme_sync;

import core.stdc.string : memcpy;
import core.thread : Thread;
import std.algorithm : clamp;
import std.conv : to;
import std.file : exists, mkdirRecurse, readText, write;
import std.path : buildPath, dirName;
import std.process : environment;
import std.string : strip, toLower, split, startsWith;

import dew : ColorRgba;
import dui.app : DuiApp;
import dui.color : colorToHex, tryParseHexColor;
import dui.controls.pickers : ColorPickerState;
import dui.theme : ChromaAccent, ChromaTarget, systemPrefersDark, ThemeMode, ThemeTokens;
import dui.window.theme_queue : defaultThemeQueueInterWindowDelayMs, defaultThemeQueueNamespace,
    defaultThemeTransitionLerpMs, ThemeQueuePriority, ThemeTransitionCoordinator;
import kdl.parse : kdlParse = parseKdl;

import devcentr.ui.theme : defaultDarkThemeId, defaultLightThemeId, resolvePresetTokens;

enum string themeSyncShmName = "Local\\DevCentr.ThemeSync.v1";
enum string themeSyncMsgName = "DevCentr.ThemeSync.v1";

/// Global mode stored in `theme-sync.kdl` and shared memory.
enum ThemeSyncMode : ubyte
{
    system = 0,
    light  = 1,
    dark   = 2,
}

string themeSyncModeToString(ThemeSyncMode m) @safe @nogc pure nothrow
{
    final switch (m)
    {
    case ThemeSyncMode.system: return "system";
    case ThemeSyncMode.light:  return "light";
    case ThemeSyncMode.dark:   return "dark";
    }
}

ThemeSyncMode parseThemeSyncMode(const(char)[] s) @safe pure
{
    const low = s.strip.toLower;
    if (low == "light") return ThemeSyncMode.light;
    if (low == "dark") return ThemeSyncMode.dark;
    return ThemeSyncMode.system;
}

/// Global ecosystem theme settings shared by every DevCentr app.
struct GlobalThemeSyncState
{
    ThemeSyncMode mode = ThemeSyncMode.system;
    string lightThemeId = defaultLightThemeId;
    string darkThemeId = defaultDarkThemeId;
    ulong epoch = 1;

    bool resolvedIsDark() const @trusted nothrow
    {
        if (mode == ThemeSyncMode.light) return false;
        if (mode == ThemeSyncMode.dark) return true;
        return systemPrefersDark();
    }
}

/// Per-app theme override. Light/Dark mode ALWAYS stays synced with the ecosystem!
struct AppThemeOverride
{
    string appId;
    bool followGlobal = true;
    string lightThemeId = defaultLightThemeId;
    string darkThemeId = defaultDarkThemeId;
    ChromaAccent chroma;
}

/// Full serialized store matching `%LOCALAPPDATA%\DevCentr\theme-sync.kdl`.
struct ThemeSyncStoreData
{
    GlobalThemeSyncState global;
    AppThemeOverride[string] apps;
}

string defaultThemeSyncPath() @trusted
{
    version (Windows)
    {
        const la = environment.get("LOCALAPPDATA", "");
        if (la.length)
            return buildPath(la, "DevCentr", "theme-sync.kdl");
    }
    const home = environment.get("HOME", environment.get("USERPROFILE", "."));
    return buildPath(home, ".config", "devcentr", "theme-sync.kdl");
}

string formatChromaTargets(uint targets) @safe
{
    string[] parts;
    if (targets & ChromaTarget.border)    parts ~= "border";
    if (targets & ChromaTarget.text)      parts ~= "text";
    if (targets & ChromaTarget.fill)      parts ~= "fill";
    if (targets & ChromaTarget.focusRing) parts ~= "focus";
    if (targets & ChromaTarget.selection) parts ~= "selection";
    if (targets & ChromaTarget.icon)      parts ~= "icon";
    if (targets & ChromaTarget.badge)     parts ~= "badge";
    if (!parts.length) return "none";
    string out_;
    foreach (i, p; parts)
    {
        if (i > 0) out_ ~= ",";
        out_ ~= p;
    }
    return out_;
}

uint parseChromaTargets(const(char)[] s) @safe pure
{
    uint mask = ChromaTarget.none;
    foreach (raw; s.split(","))
    {
        const t = raw.strip.toLower;
        if (t == "border") mask |= ChromaTarget.border;
        else if (t == "text") mask |= ChromaTarget.text;
        else if (t == "fill") mask |= ChromaTarget.fill;
        else if (t == "focus" || t == "focusring") mask |= ChromaTarget.focusRing;
        else if (t == "selection") mask |= ChromaTarget.selection;
        else if (t == "icon") mask |= ChromaTarget.icon;
        else if (t == "badge") mask |= ChromaTarget.badge;
        else if (t == "all") mask |= ChromaTarget.all;
    }
    return mask == ChromaTarget.none ? ChromaTarget.chromeOutline : mask;
}

/// Serialize `ThemeSyncStoreData` to clean KDL.
string serializeThemeSyncKdl(const ref ThemeSyncStoreData data) @safe
{
    string s = "// DevCentr Ecosystem Frame-Synced Theme Store\n";
    s ~= "theme-sync {\n";
    s ~= "    mode \"" ~ themeSyncModeToString(data.global.mode) ~ "\"\n";
    s ~= "    light-theme \"" ~ (data.global.lightThemeId.length ? data.global.lightThemeId : defaultLightThemeId) ~ "\"\n";
    s ~= "    dark-theme \"" ~ (data.global.darkThemeId.length ? data.global.darkThemeId : defaultDarkThemeId) ~ "\"\n";
    s ~= "    epoch " ~ to!string(data.global.epoch) ~ "\n";
    s ~= "}\n";
    foreach (id, ref ao; data.apps)
    {
        s ~= "\napp \"" ~ id ~ "\" {\n";
        s ~= "    follow-global " ~ (ao.followGlobal ? "true" : "false") ~ "\n";
        s ~= "    light-theme \"" ~ (ao.lightThemeId.length ? ao.lightThemeId : defaultLightThemeId) ~ "\"\n";
        s ~= "    dark-theme \"" ~ (ao.darkThemeId.length ? ao.darkThemeId : defaultDarkThemeId) ~ "\"\n";
        s ~= "    chroma-enabled " ~ (ao.chroma.enabled ? "true" : "false") ~ "\n";
        s ~= "    chroma-hex \"" ~ colorToHex(ao.chroma.chroma) ~ "\"\n";
        s ~= "    chroma-targets \"" ~ formatChromaTargets(ao.chroma.targets) ~ "\"\n";
        s ~= "    chroma-strength " ~ to!string(cast(int)(clamp(ao.chroma.strength, 0f, 1f) * 100f + 0.5f)) ~ "\n";
        s ~= "}\n";
    }
    return s;
}

/// Parse `theme-sync.kdl` safely (returns default System mode if malformed or empty).
ThemeSyncStoreData parseThemeSyncKdl(string text) @trusted
{
    ThemeSyncStoreData data;
    if (!text.strip.length)
        return data;
    try
    {
        auto doc = kdlParse(text);
        foreach (node; doc.nodes)
        {
            if (node.name == "theme-sync")
            {
                foreach (ch; node.children)
                {
                    if (ch.name == "mode" && ch.arguments.length)
                        data.global.mode = parseThemeSyncMode(ch.arguments[0].asString);
                    else if (ch.name == "light-theme" && ch.arguments.length)
                        data.global.lightThemeId = ch.arguments[0].asString;
                    else if (ch.name == "dark-theme" && ch.arguments.length)
                        data.global.darkThemeId = ch.arguments[0].asString;
                    else if (ch.name == "epoch" && ch.arguments.length)
                    {
                        try
                            data.global.epoch = cast(ulong) ch.arguments[0].asInt;
                        catch (Exception) {}
                    }
                }
            }
            else if (node.name == "app" && node.arguments.length)
            {
                AppThemeOverride ao;
                ao.appId = node.arguments[0].asString;
                foreach (ch; node.children)
                {
                    if (ch.name == "follow-global" && ch.arguments.length)
                    {
                        try ao.followGlobal = ch.arguments[0].asBool; catch (Exception) {}
                    }
                    else if (ch.name == "light-theme" && ch.arguments.length)
                        ao.lightThemeId = ch.arguments[0].asString;
                    else if (ch.name == "dark-theme" && ch.arguments.length)
                        ao.darkThemeId = ch.arguments[0].asString;
                    else if (ch.name == "chroma-enabled" && ch.arguments.length)
                    {
                        try ao.chroma.enabled = ch.arguments[0].asBool; catch (Exception) {}
                    }
                    else if (ch.name == "chroma-hex" && ch.arguments.length)
                    {
                        ColorRgba col;
                        if (tryParseHexColor(ch.arguments[0].asString, col))
                            ao.chroma.chroma = col;
                    }
                    else if (ch.name == "chroma-targets" && ch.arguments.length)
                        ao.chroma.targets = parseChromaTargets(ch.arguments[0].asString);
                    else if (ch.name == "chroma-strength" && ch.arguments.length)
                    {
                        try
                            ao.chroma.strength = clamp(ch.arguments[0].asInt / 100.0f, 0f, 1f);
                        catch (Exception) {}
                    }
                }
                data.apps[ao.appId] = ao;
            }
        }
    }
    catch (Exception)
    {
        // Keep safe defaults
    }
    if (!data.global.lightThemeId.length) data.global.lightThemeId = defaultLightThemeId;
    if (!data.global.darkThemeId.length) data.global.darkThemeId = defaultDarkThemeId;
    return data;
}

ThemeSyncStoreData loadThemeSyncStore(string path = null) @trusted
{
    const p = path.length ? path : defaultThemeSyncPath();
    if (!exists(p))
        return ThemeSyncStoreData.init;
    try
        return parseThemeSyncKdl(readText(p));
    catch (Exception)
        return ThemeSyncStoreData.init;
}

void saveThemeSyncStore(const ref ThemeSyncStoreData data, string path = null) @trusted
{
    const p = path.length ? path : defaultThemeSyncPath();
    try
    {
        const dir = dirName(p);
        if (!exists(dir))
            mkdirRecurse(dir);
        write(p, serializeThemeSyncKdl(data));
    }
    catch (Exception)
    {
    }
}

/// Shared-memory packet laid out identically across every DevCentr process (256 bytes).
align(8) struct SharedThemePacket
{
    uint seq;               // even = stable, odd = writer in progress (seqlock)
    uint originPid;
    long applyAtQpc;        // legacy field (0 = staggered queue mode, no VBlank barrier)
    long qpcFreq;
    ubyte mode;             // ThemeSyncMode
    ubyte resolvedDark;     // 0 = light, 1 = dark
    ubyte[2] reserved;
    uint lightIdLen;
    uint darkIdLen;
    char[48] lightThemeId;
    char[48] darkThemeId;
    uint activeWindowCount;
    ubyte[116] pad;
}
static assert(SharedThemePacket.sizeof == 256);

private void copyFixedStr(ref char[48] dst, out uint lenOut, const(char)[] src) @trusted @nogc nothrow
{
    dst[] = 0;
    const n = src.length < 47 ? src.length : 47;
    if (n > 0)
        memcpy(dst.ptr, src.ptr, n);
    lenOut = cast(uint) n;
}

private string readFixedStr(const ref char[48] src, uint len) @trusted pure
{
    const n = len <= 47 ? len : 47;
    return src[0 .. n].idup;
}

version (Windows)
{
    import core.sys.windows.windows;
    import core.atomic : atomicFence, atomicLoad, atomicStore, MemoryOrder;

    extern (Windows) nothrow @nogc
    {
        alias DwmFlushFn = HRESULT function();
        HANDLE CreateFileMappingW(HANDLE, LPSECURITY_ATTRIBUTES, DWORD, DWORD, DWORD, LPCWSTR);
        LPVOID MapViewOfFile(HANDLE, DWORD, DWORD, DWORD, SIZE_T);
        BOOL UnmapViewOfFile(LPCVOID);
        UINT RegisterWindowMessageW(LPCWSTR);
        BOOL PostMessageW(HWND, UINT, WPARAM, LPARAM);
        BOOL QueryPerformanceCounter(LARGE_INTEGER*);
        BOOL QueryPerformanceFrequency(LARGE_INTEGER*);
        HMODULE LoadLibraryW(LPCWSTR);
        FARPROC GetProcAddress(HMODULE, LPCSTR);
        DWORD GetCurrentProcessId();
    }

    private enum DWORD PAGE_READWRITE_ = 0x04;
    private enum DWORD FILE_MAP_ALL_ACCESS_ = 0xF001F;
    private enum HWND HWND_BROADCAST_ = cast(HWND) 0xFFFF;
    private enum UINT WM_SETTINGCHANGE_ = 0x001A;

    private __gshared UINT gThemeSyncMsg = 0;
    private __gshared DwmFlushFn gDwmFlush = null;
    private __gshared bool gDwmProbed = false;

    /// Registered Win32 broadcast message ID for DevCentr frame-synced theme updates.
    UINT devCentrThemeSyncMessage() @trusted nothrow
    {
        if (gThemeSyncMsg == 0)
        {
            const w = "DevCentr.ThemeSync.v1"w;
            gThemeSyncMsg = RegisterWindowMessageW(w.ptr);
        }
        return gThemeSyncMsg;
    }

    /// Best-effort DWM VBlank barrier (`dwmapi.dll!DwmFlush`) so all apps swap on the same frame.
    void syncToDwmVBlank() @trusted nothrow
    {
        if (!gDwmProbed)
        {
            gDwmProbed = true;
            const w = "dwmapi.dll"w;
            if (auto h = LoadLibraryW(w.ptr))
                gDwmFlush = cast(DwmFlushFn) GetProcAddress(h, "DwmFlush");
        }
        if (gDwmFlush !is null)
            gDwmFlush();
    }
}

/// Apply resolved theme tokens and dark flag to a `DuiApp` (safe before or after `app.init`).
void applyTokensToApp(ref DuiApp app, ThemeTokens tokens, bool isDark, float durationMs = 0f) @safe @nogc nothrow
{
    app.theme.setTokens(tokens, isDark ? ThemeMode.dark : ThemeMode.light, durationMs);
    app.dew.windowBackground = tokens.colors.windowBackground;
}

/// Callback invoked right at the synchronized frame boundary with resolved tokens and dark flag.
alias ThemeSyncApplyFn = void delegate(ThemeTokens tokens, bool isDark, long applyAtQpc) @trusted;

/// Client embedded inside each DevCentr app to stay frame-synced with the ecosystem theme bus.
final class ThemeSyncClient
{
    string appId;
    string storePath;
    ThemeSyncStoreData store;
    AppThemeOverride appOverride;
    ThemeSyncApplyFn onApply;
    long pendingApplyAtQpc;
    long lastSeenQpcFreq;
    uint lastSeenSeq;
    float lerpDurationMs = defaultThemeTransitionLerpMs;
    ColorPickerState accentPickerState;
    private ThemeTransitionCoordinator _transitionQueue;

    version (Windows)
    {
        private HANDLE _hMap = null;
        private SharedThemePacket* _pkt = null;
        private bool _countedWindow = false;
    }

    this(string appId, AppThemeOverride defaultOverride = AppThemeOverride.init,
        ThemeSyncApplyFn onApply = null, string customStorePath = null) @trusted
    {
        this.appId = appId;
        this.storePath = customStorePath.length ? customStorePath : defaultThemeSyncPath();
        this.onApply = onApply;
        this.accentPickerState = new ColorPickerState();

        store = loadThemeSyncStore(this.storePath);
        if (auto p = appId in store.apps)
            appOverride = *p;
        else
        {
            appOverride = defaultOverride;
            appOverride.appId = appId;
            if (!appOverride.lightThemeId.length) appOverride.lightThemeId = defaultLightThemeId;
            if (!appOverride.darkThemeId.length) appOverride.darkThemeId = defaultDarkThemeId;
        }
        if (appOverride.chroma.enabled)
            this.accentPickerState.syncFromColor(appOverride.chroma.chroma);

        version (Windows)
        {
            openSharedMemory();
            syncFromSharedMemory(false);
        }
    }

    /// Attach this client's host HWND to the cross-stack staggered theme transition queue.
    void attachWindow(
        void* hwnd,
        string queueNamespace = defaultThemeQueueNamespace,
        uint interWindowDelayMs = defaultThemeQueueInterWindowDelayMs) @trusted
    {
        if (_transitionQueue !is null)
        {
            _transitionQueue.detach();
            _transitionQueue = null;
        }
        if (hwnd is null)
            return;
        _transitionQueue = new ThemeTransitionCoordinator(
            hwnd,
            (bool, float) @trusted {
                bool resolvedDark;
                auto toks = resolveCurrentTokens(resolvedDark);
                if (onApply !is null)
                    onApply(toks, resolvedDark, 0);
            },
            queueNamespace,
            interWindowDelayMs,
            lerpDurationMs);
        _transitionQueue.setCurrentDark(currentIsDark());
    }

    /// Register a fixed OS/shell/widget role priority (e.g. `hostShell`, `systemOverlay`, `desktopSurface`).
    void setRolePriority(ThemeQueuePriority role) @trusted nothrow
    {
        if (_transitionQueue !is null)
            _transitionQueue.setRolePriority(role);
    }

    /// Revert to automatic window-state priority detection.
    void clearRolePriority() @trusted nothrow
    {
        if (_transitionQueue !is null)
            _transitionQueue.clearRolePriority();
    }

    /// Report whether the app's theme lerp animation is still running so the queue holds its turn until finished.
    void updateAnimationState(bool stillAnimating) @trusted
    {
        if (_transitionQueue !is null)
            _transitionQueue.updateAnimationState(stillAnimating);
    }

    /// Explicitly release the active transition turn (for snapped or custom-animated hosts).
    void notifyTransitionFinished() @trusted
    {
        if (_transitionQueue !is null)
            _transitionQueue.notifyTransitionFinished();
    }

    /// Returns true if this window currently holds the active transition turn.
    bool isTransitionActive() const @safe @nogc pure nothrow
    {
        return _transitionQueue !is null && _transitionQueue.isActiveTurn();
    }

    /// Returns true if this window is waiting in the staggered transition queue.
    bool isTransitionQueued() const @safe @nogc pure nothrow
    {
        return _transitionQueue !is null && _transitionQueue.isQueued();
    }

    void detach() @trusted nothrow
    {
        if (_transitionQueue !is null)
        {
            _transitionQueue.detach();
            _transitionQueue = null;
        }
        version (Windows)
        {
            if (_pkt !is null && _countedWindow)
            {
                import core.atomic : atomicOp;
                const prev = atomicLoad!(MemoryOrder.acq)(_pkt.activeWindowCount);
                if (prev > 0)
                    atomicOp!"-="(*cast(shared(uint)*)&_pkt.activeWindowCount, 1u);
                _countedWindow = false;
            }
            if (_pkt !is null)
            {
                UnmapViewOfFile(_pkt);
                _pkt = null;
            }
            if (_hMap !is null)
            {
                CloseHandle(_hMap);
                _hMap = null;
            }
        }
    }

    ~this() @trusted nothrow
    {
        detach();
    }

    version (Windows)
    private void openSharedMemory() @trusted nothrow
    {
        if (_pkt !is null)
            return;
        const w = "Local\\DevCentr.ThemeSync.v1"w;
        _hMap = CreateFileMappingW(INVALID_HANDLE_VALUE, null, PAGE_READWRITE_,
            0, cast(DWORD) SharedThemePacket.sizeof, w.ptr);
        if (_hMap !is null)
        {
            _pkt = cast(SharedThemePacket*) MapViewOfFile(_hMap, FILE_MAP_ALL_ACCESS_,
                0, 0, SharedThemePacket.sizeof);
            if (_pkt !is null && !_countedWindow)
            {
                import core.atomic : atomicOp;
                atomicOp!"+="(*cast(shared(uint)*)&_pkt.activeWindowCount, 1u);
                _countedWindow = true;
            }
        }
    }

    /// Resolve effective `ThemeTokens` for this app given current global state + per-app override.
    ThemeTokens resolveCurrentTokens(out bool isDark) const @trusted
    {
        isDark = store.global.resolvedIsDark();
        const string pid = appOverride.followGlobal
            ? (isDark ? store.global.darkThemeId : store.global.lightThemeId)
            : (isDark ? appOverride.darkThemeId : appOverride.lightThemeId);
        return resolvePresetTokens(pid, isDark, appOverride.chroma);
    }

    bool currentIsDark() const @trusted nothrow
    {
        return store.global.resolvedIsDark();
    }

    /// Publish a global mode/preset change to shared memory, broadcast to all running apps,
    /// enqueue local application without blocking the UI thread, and save KDL asynchronously.
    void publishGlobalChange(ThemeSyncMode mode, string lightThemeId = null, string darkThemeId = null) @trusted
    {
        store.global.mode = mode;
        if (lightThemeId.length) store.global.lightThemeId = lightThemeId;
        if (darkThemeId.length) store.global.darkThemeId = darkThemeId;
        store.global.epoch++;

        const bool isDark = store.global.resolvedIsDark();

        version (Windows)
        {
            openSharedMemory();
            LARGE_INTEGER freq;
            QueryPerformanceFrequency(&freq);
            lastSeenQpcFreq = freq.QuadPart;

            if (_pkt !is null)
            {
                const uint prevSeq = atomicLoad!(MemoryOrder.acq)(_pkt.seq);
                const uint oddSeq = (prevSeq & ~1u) + 1u;
                atomicStore!(MemoryOrder.rel)(_pkt.seq, oddSeq);
                _pkt.originPid = GetCurrentProcessId();
                _pkt.applyAtQpc = 0; // Staggered queue mode (no simultaneous VBlank barrier)
                _pkt.qpcFreq = freq.QuadPart;
                _pkt.mode = cast(ubyte) mode;
                _pkt.resolvedDark = isDark ? 1 : 0;
                copyFixedStr(_pkt.lightThemeId, _pkt.lightIdLen, store.global.lightThemeId);
                copyFixedStr(_pkt.darkThemeId, _pkt.darkIdLen, store.global.darkThemeId);
                atomicFence();
                const uint evenSeq = oddSeq + 1u;
                atomicStore!(MemoryOrder.rel)(_pkt.seq, evenSeq);
                lastSeenSeq = evenSeq;
                PostMessageW(HWND_BROADCAST_, devCentrThemeSyncMessage(), evenSeq, 0);
            }
        }

        const snapCopy = store;
        const pCopy = storePath;
        try
        {
            auto t = new Thread(() @trusted { saveThemeSyncStore(snapCopy, pCopy); });
            t.isDaemon = true;
            t.start();
        }
        catch (Exception)
        {
            saveThemeSyncStore(snapCopy, pCopy);
        }

        triggerLocalApply(isDark, true);
    }

    /// Update only this app's preset override / chroma accent (Light/Dark stays globally synced!).
    void setAppOverride(bool followGlobal, string lightId, string darkId, ChromaAccent chroma) @trusted
    {
        appOverride.appId = appId;
        appOverride.followGlobal = followGlobal;
        if (lightId.length) appOverride.lightThemeId = lightId;
        if (darkId.length) appOverride.darkThemeId = darkId;
        appOverride.chroma = chroma;
        store.apps[appId] = appOverride;
        saveThemeSyncStore(store, storePath);

        bool isDark;
        auto toks = resolveCurrentTokens(isDark);
        if (onApply !is null)
            onApply(toks, isDark, 0);
    }

    /// Toggle global Light/Dark (if currently System, flips opposite to current OS appearance).
    void toggleGlobalLightDark() @trusted
    {
        const nextMode = currentIsDark() ? ThemeSyncMode.light : ThemeSyncMode.dark;
        publishGlobalChange(nextMode);
    }

    /// Read latest shared-memory packet atomically (returns true if newer than `lastSeenSeq`).
    bool syncFromSharedMemory(bool fireCallback = true) @trusted
    {
        version (Windows)
        {
            if (_pkt is null)
                return false;
            SharedThemePacket snap;
            foreach (_; 0 .. 8)
            {
                const s1 = atomicLoad!(MemoryOrder.acq)(_pkt.seq);
                if (s1 == 0 || (s1 & 1u) != 0)
                    continue;
                snap = *_pkt;
                atomicFence();
                const s2 = atomicLoad!(MemoryOrder.acq)(_pkt.seq);
                if (s1 == s2)
                {
                    if (s1 == lastSeenSeq)
                        return false;
                    lastSeenSeq = s1;
                    store.global.mode = cast(ThemeSyncMode)(snap.mode <= 2 ? snap.mode : 0);
                    const lid = readFixedStr(snap.lightThemeId, snap.lightIdLen);
                    const did = readFixedStr(snap.darkThemeId, snap.darkIdLen);
                    if (lid.length) store.global.lightThemeId = lid;
                    if (did.length) store.global.darkThemeId = did;
                    lastSeenQpcFreq = snap.qpcFreq;
                    pendingApplyAtQpc = snap.applyAtQpc;
                    if (fireCallback)
                        triggerLocalApply(currentIsDark(), true);
                    return true;
                }
            }
        }
        return false;
    }

    /// Handle incoming Win32 message; returns true when message was consumed as a theme sync event.
    bool handleWin32Message(uint msg, size_t wp = 0, ptrdiff_t lp = 0) @trusted
    {
        if (_transitionQueue !is null && _transitionQueue.handleWin32Message(msg, wp, lp))
            return true;
        version (Windows)
        {
            if (msg == devCentrThemeSyncMessage())
                return syncFromSharedMemory(true);
            if (msg == WM_SETTINGCHANGE_ && store.global.mode == ThemeSyncMode.system)
            {
                if (_transitionQueue !is null)
                    return _transitionQueue.handleSystemSettingChange(lp, systemPrefersDark());
                bool isDark;
                auto toks = resolveCurrentTokens(isDark);
                if (onApply !is null)
                    onApply(toks, isDark, 0);
                return true;
            }
        }
        return false;
    }

    private void triggerLocalApply(bool isDark, bool forceEvenIfSame) @trusted
    {
        if (_transitionQueue !is null)
        {
            _transitionQueue.setLerpDurationMs(lerpDurationMs);
            _transitionQueue.enqueueTransition(isDark, forceEvenIfSame);
            return;
        }
        bool resolvedDark;
        auto toks = resolveCurrentTokens(resolvedDark);
        if (onApply !is null)
            onApply(toks, resolvedDark, 0);
    }
}

unittest
{
    // Round-trip KDL serialization + per-app override preserving global dark mode
    ThemeSyncStoreData s;
    s.global.mode = ThemeSyncMode.dark;
    s.global.lightThemeId = "paper";
    s.global.darkThemeId = "oled";
    s.global.epoch = 7;

    AppThemeOverride ao;
    ao.appId = "gent-mail";
    ao.followGlobal = false;
    ao.lightThemeId = "day";
    ao.darkThemeId = "dusk";
    ao.chroma = ChromaAccent(true, ColorRgba.rgb(224, 36, 154), ChromaTarget.chromeOutline, 0.85f);
    s.apps["gent-mail"] = ao;

    const kdlText = serializeThemeSyncKdl(s);
    const parsed = parseThemeSyncKdl(kdlText);
    assert(parsed.global.mode == ThemeSyncMode.dark);
    assert(parsed.global.lightThemeId == "paper");
    assert(parsed.global.darkThemeId == "oled");
    assert(parsed.global.epoch == 7);
    assert("gent-mail" in parsed.apps);
    assert(!parsed.apps["gent-mail"].followGlobal);
    assert(parsed.apps["gent-mail"].chroma.enabled);
    assert(parsed.apps["gent-mail"].chroma.chroma == ColorRgba.rgb(224, 36, 154));

    // Default state always tracks OS System mode
    ThemeSyncStoreData def;
    assert(def.global.mode == ThemeSyncMode.system);

    // applyTokensToApp preserves both dark mode and chroma tint before and after app.init()
    import dew.backend.software : SoftwareBackend;
    import dew.dsl : Text, UiBuilder;
    import std.file : remove, tempDir;
    import std.path : buildPath;

    const tmpPath = buildPath(tempDir(), "devcentr-ui-theme-sync-test.kdl");
    scope (exit) { if (exists(tmpPath)) remove(tmpPath); }
    saveThemeSyncStore(s, tmpPath);

    auto client = new ThemeSyncClient("gent-mail", AppThemeOverride.init, null, tmpPath);
    bool resolvedDark;
    auto resolved = client.resolveCurrentTokens(resolvedDark);
    assert(resolvedDark);
    assert(resolved.chroma.enabled);
    assert(resolved.chroma.chroma == ColorRgba.rgb(224, 36, 154));

    DuiApp testApp;
    applyTokensToApp(testApp, resolved, resolvedDark, 0f);
    testApp.init((ref UiBuilder ui) => Text("ok").fontSize(13), new SoftwareBackend(120, 60));
    assert(testApp.theme.mode == ThemeMode.dark);
    assert(testApp.theme.current.chroma.enabled);
    assert(testApp.theme.current.chroma.chroma == ColorRgba.rgb(224, 36, 154));
    assert(testApp.dew.windowBackground == resolved.colors.windowBackground);

    // Re-applying after init keeps mode and tint intact
    applyTokensToApp(testApp, resolved, resolvedDark, 0f);
    assert(testApp.theme.mode == ThemeMode.dark);
    assert(testApp.theme.current.chroma.enabled);

    // Queue attachment helpers remain safe when detached/unattached
    client.attachWindow(null);
    assert(!client.isTransitionActive());
    assert(!client.isTransitionQueued());
    client.updateAnimationState(false);
    client.notifyTransitionFinished();
    assert(client.lerpDurationMs == defaultThemeTransitionLerpMs);
}
