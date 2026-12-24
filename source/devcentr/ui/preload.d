/// Cross-app preloading broker (Tier 0 OS standby cache warming + Tier 1 opt-in
/// warm-skeleton named-pipe activation) and ready-event signaling.
module devcentr.ui.preload;

import core.thread : Thread;
import std.conv : to;
import std.file : exists, isFile;
import std.process : Config, spawnProcess;
import std.string : startsWith, strip;

version (Windows)
{
    import core.sys.windows.windows;
    import std.utf : toUTF16z;

    extern (Windows) nothrow @nogc
    {
        HANDLE CreateEventW(LPSECURITY_ATTRIBUTES, BOOL, BOOL, LPCWSTR);
        HANDLE OpenEventW(DWORD, BOOL, LPCWSTR);
        BOOL SetEvent(HANDLE);
        DWORD WaitForSingleObject(HANDLE, DWORD);
        BOOL ReadFile(HANDLE, LPVOID, DWORD, LPDWORD, LPOVERLAPPED);
        HANDLE CreateFileW(LPCWSTR, DWORD, DWORD, LPSECURITY_ATTRIBUTES, DWORD, DWORD, HANDLE);
        DWORD GetTickCount();
    }

    private enum DWORD EVENT_MODIFY_STATE_ = 0x0002;
    private enum DWORD GENERIC_READ_ = 0x80000000;
    private enum DWORD FILE_SHARE_READ_ = 0x00000001;
    private enum DWORD OPEN_EXISTING_ = 3;
    private enum DWORD FILE_FLAG_SEQUENTIAL_SCAN_ = 0x08000000;
}

/// Extract `--preload-skeleton` and optional `--preload-pipe=<pipe>` from argv.
bool isPreloadSkeletonMode(string[] args, out string pipeName) @safe pure
{
    bool skeleton = false;
    foreach (a; args)
    {
        if (a == "--preload-skeleton")
            skeleton = true;
        else if (a.startsWith("--preload-pipe="))
            pipeName = a["--preload-pipe=".length .. $];
    }
    return skeleton;
}

/// Extract `--devcentr-ready-event=<name>` passed by a calling app's `LaunchOverlay`.
string extractReadyEventName(string[] args) @safe pure
{
    foreach (a; args)
        if (a.startsWith("--devcentr-ready-event="))
            return a["--devcentr-ready-event=".length .. $];
    return "";
}

/// Called by the target app immediately after its first painted frame (`ShowWindow` + first paint)
/// so the calling app dismisses its launch overlay at the exact moment the window appears.
void signalAppReadyFromArgs(string[] args) @trusted nothrow
{
    try
    {
        const evName = extractReadyEventName(args);
        if (!evName.length)
            return;
        version (Windows)
        {
            if (auto h = OpenEventW(EVENT_MODIFY_STATE_, FALSE, evName.toUTF16z))
            {
                SetEvent(h);
                CloseHandle(h);
            }
        }
    }
    catch (Exception)
    {
    }
}

/// Tier 0 prewarm: sequentially read executable/DLL pages on a low-priority background thread
/// so the OS places them into standby file cache with 0 MB private RAM overhead.
void warmBinaryCacheAsync(string[] paths) @trusted
{
    if (!paths.length)
        return;
    string[] copy;
    foreach (p; paths)
        if (p.length && exists(p) && isFile(p))
            copy ~= p;
    if (!copy.length)
        return;

    auto t = new Thread(() @trusted {
        version (Windows)
        {
            ubyte[65536] buf;
            foreach (p; copy)
            {
                HANDLE h = CreateFileW(p.toUTF16z, GENERIC_READ_, FILE_SHARE_READ_, null,
                    OPEN_EXISTING_, FILE_FLAG_SEQUENTIAL_SCAN_, null);
                if (h == INVALID_HANDLE_VALUE)
                    continue;
                // Touch first 8 MiB sequentially (headers, .text, .rdata, .rsrc) to warm page cache.
                size_t total = 0;
                enum size_t cap = 8 * 1024 * 1024;
                while (total < cap)
                {
                    DWORD got = 0;
                    if (!ReadFile(h, buf.ptr, cast(DWORD) buf.length, &got, null) || got == 0)
                        break;
                    total += got;
                }
                CloseHandle(h);
            }
        }
    });
    t.isDaemon = true;
    t.start();
}

/// Create a unique named Win32 ready event handle + name for coordinating one launch.
struct ReadyEventToken
{
    string name;
    version (Windows)
        HANDLE handle = null;

    static ReadyEventToken create(string appId) @trusted nothrow
    {
        ReadyEventToken tok;
        version (Windows)
        {
            static uint seq = 0;
            seq++;
            try
            {
                tok.name = "Local\\DevCentr.Ready." ~ appId ~ "." ~ to!string(GetTickCount()) ~ "." ~ to!string(seq);
                tok.handle = CreateEventW(null, TRUE, FALSE, tok.name.toUTF16z);
            }
            catch (Exception)
            {
                tok.name = "Local\\DevCentr.Ready.app";
            }
        }
        return tok;
    }

    bool isSignaled() const @trusted nothrow
    {
        version (Windows)
        {
            if (handle is null)
                return false;
            return WaitForSingleObject(cast(HANDLE) handle, 0) == WAIT_OBJECT_0;
        }
        else
        {
            return false;
        }
    }

    void close() @trusted nothrow
    {
        version (Windows)
        {
            if (handle !is null)
            {
                CloseHandle(handle);
                handle = null;
            }
        }
    }
}

/// Tier 1 opt-in lazy warm-skeleton broker (capped at `maxWarmSlots`, depth-1 linked apps).
struct PreloadBroker
{
    size_t maxWarmSlots = 2;
    string[] warmedOrder;

    /// Spawn a target executable with `--devcentr-ready-event=<name>` and return its token.
    ReadyEventToken launchWithReadySignal(string appId, string exePath, string[] extraArgs = null) @trusted
    {
        auto tok = ReadyEventToken.create(appId);
        string[] argv = [exePath];
        foreach (a; extraArgs)
            argv ~= a;
        if (tok.name.length)
            argv ~= "--devcentr-ready-event=" ~ tok.name;
        spawnProcess(argv, null, Config.suppressConsole | Config.detached);
        return tok;
    }
}

unittest
{
    string pipe;
    assert(!isPreloadSkeletonMode(["app.exe"], pipe));
    assert(isPreloadSkeletonMode(["app.exe", "--preload-skeleton", "--preload-pipe=\\\\.\\pipe\\test"], pipe));
    assert(pipe == "\\\\.\\pipe\\test");
    assert(extractReadyEventName(["app.exe", "--devcentr-ready-event=Local\\DevCentr.Ready.1"]) == "Local\\DevCentr.Ready.1");
}
