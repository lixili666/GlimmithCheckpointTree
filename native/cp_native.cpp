// cp_native.dll - native helper for the Checkpoint Tree mod of The Artisan of Glimmith.
//
// Loaded by the Lua side through package.loadlib(path, "cp_run"). cp_run is a lua_CFunction
// shaped entry point that ignores the Lua stack; Lua writes bridge/cmd.txt first and reads
// bridge/resp.bin afterwards. This avoids linking any Lua runtime or UE4SS library.
//
// The memory offsets and native function RVAs below target Steam build 27636403
// (2026-12-24). They are verified by signature before use; on a different build every
// command fails cleanly with an error instead of touching memory.
#define NOMINMAX
#include <Windows.h>

#include <atomic>
#include <cstdint>
#include <cstdio>
#include <cstring>
#include <string>
#include <vector>

namespace
{
    // ---- target build ----------------------------------------------------------------
    constexpr uintptr_t kRvaSetEdge = 0xE05320;       // (grid, edge*, uint8 state, int32 drawOrder)
    constexpr uintptr_t kRvaSetCellColor = 0xE04AA0;  // (grid, cell*, int32)
    constexpr uintptr_t kRvaSetCellRegion = 0xE04BD0; // (grid, cell*, int32)
    constexpr uintptr_t kRvaGridRefresh = 0xDBF3F0;   // (grid)
    constexpr uintptr_t kRvaGridUndo = 0xE22DB0;      // (grid)
    constexpr uintptr_t kRvaClearUndoStack = 0xDBBC90; // (TArray<0x70-byte entry>*, int)
    constexpr uintptr_t kRvaCubeEnter = 0xDCE510;     // (cube)
    constexpr uintptr_t kRvaEdgeVtbl = 0x37FB630;
    constexpr uintptr_t kRvaEdgeInBounds = 0xDD6A30;
    constexpr uintptr_t kRvaCellVtbl = 0x37FB5E0;

    constexpr size_t kEdgesH = 0x110;
    constexpr size_t kEdgesHStride = 0x124;
    constexpr size_t kEdgesV = 0x128;
    constexpr size_t kEdgesVStride = 0x13C;
    constexpr size_t kCellColors = 0xE0;
    constexpr size_t kCellColorsStride = 0xF4;
    constexpr size_t kCellRegions = 0xF8;
    constexpr size_t kCellRegionsStride = 0x10C;
    constexpr size_t kGridActive = 0x3E0;
    constexpr size_t kGridHistoryDepth = 0x3C8;
    constexpr size_t kRedoStack = 0x3D0;
    constexpr size_t kHistoryMode = 0x3EA;
    constexpr size_t kCubeUnlocked = 0x588;
    constexpr size_t kCubeDisplay = 0x5A8;

    constexpr size_t kBoardOffs[4] = {kEdgesH, kEdgesV, kCellColors, kCellRegions};
    constexpr size_t kBoardStride[4] = {kEdgesHStride, kEdgesVStride, kCellColorsStride, kCellRegionsStride};
    constexpr size_t kBoardElem[4] = {1, 1, 4, 4};
    constexpr uint32_t kSnapVersion = 1;
    constexpr size_t kSnapHeader = 28; // magic(4) + version(4) + depth(4) + counts[4]

    struct Sig
    {
        uintptr_t rva;
        uint8_t bytes[16];
    };
    constexpr Sig kSigs[] = {
        {kRvaSetEdge, {0x40, 0x53, 0x55, 0x56, 0x57, 0x48, 0x83, 0xEC, 0x38, 0x80, 0xB9, 0xE0, 0x03, 0x00, 0x00, 0x00}},
        {kRvaSetCellColor, {0x40, 0x53, 0x57, 0x41, 0x56, 0x48, 0x83, 0xEC, 0x30, 0x80, 0xB9, 0xE0, 0x03, 0x00, 0x00, 0x00}},
        {kRvaSetCellRegion, {0x40, 0x53, 0x57, 0x41, 0x56, 0x48, 0x83, 0xEC, 0x30, 0x80, 0xB9, 0xE0, 0x03, 0x00, 0x00, 0x00}},
        {kRvaGridRefresh, {0x4C, 0x8B, 0xDC, 0x53, 0x56, 0x48, 0x81, 0xEC, 0x58, 0x02, 0x00, 0x00, 0x48, 0x8B, 0x05, 0xFD}},
        {kRvaGridUndo, {0x48, 0x8B, 0xC4, 0x57, 0x48, 0x81, 0xEC, 0xA0, 0x00, 0x00, 0x00, 0x48, 0x89, 0x58, 0xF0, 0x45}},
        {kRvaCubeEnter, {0x4C, 0x8B, 0xDC, 0x55, 0x53, 0x49, 0x8D, 0x6B, 0xA1, 0x48, 0x81, 0xEC, 0xC8, 0x00, 0x00, 0x00}},
    };

    struct FEdgeCoordinate
    {
        const void* vtbl;
        int32_t X;
        int32_t Y;
        uint8_t Type;
        uint8_t pad[7];
    };
    static_assert(sizeof(FEdgeCoordinate) == 0x18);

    struct FCellCoordinate
    {
        const void* vtbl;
        int32_t X;
        int32_t Y;
    };
    static_assert(sizeof(FCellCoordinate) == 0x10);

    struct InlineHook
    {
        uintptr_t target{};
        size_t stolen{};
        uint8_t original[32]{};
        void* trampoline{};
        bool installed{};
    };

    uintptr_t g_base = 0;
    bool g_sig_ok = false;
    uintptr_t g_bad_rva = 0;
    InlineHook g_undo_hook;
    std::atomic<uintptr_t> g_tracked_grid{0};
    std::atomic<int32_t> g_top_undo_depth{-1};
    std::atomic<uint64_t> g_tree_undo_requests{0};
    std::atomic<bool> g_applying{false};

    std::wstring g_bridge_dir;
    std::wstring g_log_path;
    std::wstring g_cmd_path;
    std::wstring g_resp_path;
    std::wstring g_in_path;

    template <typename T>
    T rd(uintptr_t addr)
    {
        T v{};
        std::memcpy(&v, reinterpret_cast<const void*>(addr), sizeof(T));
        return v;
    }

    void log_line(const char* fmt, ...)
    {
        if (g_log_path.empty()) return;
        FILE* f = _wfopen(g_log_path.c_str(), L"a");
        if (!f) return;
        SYSTEMTIME st{};
        GetLocalTime(&st);
        std::fprintf(f, "[%02d:%02d:%02d.%03d] ", st.wHour, st.wMinute, st.wSecond, st.wMilliseconds);
        va_list args;
        va_start(args, fmt);
        std::vfprintf(f, fmt, args);
        va_end(args);
        std::fputc('\n', f);
        std::fclose(f);
    }

    void log_wide(const wchar_t* what)
    {
        if (g_log_path.empty()) return;
        FILE* f = _wfopen(g_log_path.c_str(), L"a");
        if (!f) return;
        std::fwprintf(f, L"[path] %s\n", what);
        std::fclose(f);
    }

    void init_paths()
    {
        if (!g_bridge_dir.empty()) return;
        HMODULE self = nullptr;
        GetModuleHandleExW(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT,
                           reinterpret_cast<LPCWSTR>(&init_paths), &self);
        wchar_t buf[MAX_PATH * 4]{};
        DWORD n = GetModuleFileNameW(self, buf, static_cast<DWORD>(std::size(buf)));
        if (n == 0 || n >= std::size(buf)) return;
        std::wstring dir(buf, n);
        const size_t slash = dir.find_last_of(L"\\/");
        if (slash != std::wstring::npos) dir.resize(slash);
        const size_t slash2 = dir.find_last_of(L"\\/");
        if (slash2 != std::wstring::npos) dir.resize(slash2); // Mods/CheckpointTree
        g_bridge_dir = dir + L"\\bridge";
        CreateDirectoryW(g_bridge_dir.c_str(), nullptr);
        g_log_path = g_bridge_dir + L"\\native.log";
        g_cmd_path = g_bridge_dir + L"\\cmd.txt";
        g_resp_path = g_bridge_dir + L"\\resp.bin";
        g_in_path = g_bridge_dir + L"\\in.bin";
        log_wide(g_bridge_dir.c_str());
    }

    bool read_file(const std::wstring& path, std::vector<uint8_t>& out)
    {
        out.clear();
        FILE* f = _wfopen(path.c_str(), L"rb");
        if (!f) return false;
        std::fseek(f, 0, SEEK_END);
        const long sz = std::ftell(f);
        std::fseek(f, 0, SEEK_SET);
        if (sz < 0 || sz > 256 * 1024 * 1024) { std::fclose(f); return false; }
        out.resize(static_cast<size_t>(sz));
        const size_t got = sz > 0 ? std::fread(out.data(), 1, out.size(), f) : 0;
        std::fclose(f);
        out.resize(got);
        return true;
    }

    bool write_file(const std::wstring& path, const void* data, size_t len)
    {
        FILE* f = _wfopen(path.c_str(), L"wb");
        if (!f) return false;
        const bool ok = len == 0 || std::fwrite(data, 1, len, f) == len;
        std::fclose(f);
        return ok;
    }

    bool write_resp(const std::string& s) { return write_file(g_resp_path, s.data(), s.size()); }

    int32_t history_depth(void* grid)
    {
        if (!grid) return -1;
        return rd<int32_t>(reinterpret_cast<uintptr_t>(grid) + kGridHistoryDepth);
    }

    // ---- inline hook -----------------------------------------------------------------
    void write_abs_jump(uint8_t* at, uintptr_t dest)
    {
        at[0] = 0xFF;
        at[1] = 0x25;
        std::memset(at + 2, 0, 4);
        std::memcpy(at + 6, &dest, 8);
    }

    bool install_inline_hook(InlineHook& h, uintptr_t target, size_t stolen, void* detour)
    {
        if (h.installed || stolen < 14 || stolen > sizeof(h.original)) return false;
        auto* tramp = static_cast<uint8_t*>(VirtualAlloc(nullptr, 64, MEM_COMMIT | MEM_RESERVE, PAGE_EXECUTE_READWRITE));
        if (!tramp) return false;
        std::memcpy(h.original, reinterpret_cast<void*>(target), stolen);
        std::memcpy(tramp, h.original, stolen);
        write_abs_jump(tramp + stolen, target + stolen);
        DWORD old = 0;
        if (!VirtualProtect(reinterpret_cast<void*>(target), stolen, PAGE_EXECUTE_READWRITE, &old))
        {
            VirtualFree(tramp, 0, MEM_RELEASE);
            return false;
        }
        auto* p = reinterpret_cast<uint8_t*>(target);
        write_abs_jump(p, reinterpret_cast<uintptr_t>(detour));
        for (size_t i = 14; i < stolen; ++i) p[i] = 0x90;
        VirtualProtect(reinterpret_cast<void*>(target), stolen, old, &old);
        FlushInstructionCache(GetCurrentProcess(), reinterpret_cast<void*>(target), stolen);
        h.target = target;
        h.stolen = stolen;
        h.trampoline = tramp;
        h.installed = true;
        return true;
    }

    void __fastcall undo_detour(void* grid)
    {
        // If a save-tree action is the newest history item (it happened at the grid's
        // current undo depth), swallow this undo and let Lua consume it.
        if (!g_applying.load(std::memory_order_acquire) && grid &&
            reinterpret_cast<uintptr_t>(grid) == g_tracked_grid.load(std::memory_order_acquire))
        {
            const int32_t top = g_top_undo_depth.load(std::memory_order_acquire);
            if (top >= 0 && history_depth(grid) == top)
            {
                g_tree_undo_requests.fetch_add(1, std::memory_order_acq_rel);
                return;
            }
        }
        auto orig = reinterpret_cast<void(__fastcall*)(void*)>(g_undo_hook.trampoline);
        orig(grid);
    }

    bool game_init()
    {
        g_base = reinterpret_cast<uintptr_t>(GetModuleHandleW(nullptr));
        for (const auto& s : kSigs)
        {
            if (std::memcmp(reinterpret_cast<const void*>(g_base + s.rva), s.bytes, sizeof(s.bytes)) != 0)
            {
                g_bad_rva = s.rva;
                g_sig_ok = false;
                return false;
            }
        }
        const auto* vtbl = reinterpret_cast<const uintptr_t*>(g_base + kRvaEdgeVtbl);
        if (vtbl[4] != g_base + kRvaEdgeInBounds)
        {
            g_bad_rva = kRvaEdgeVtbl;
            g_sig_ok = false;
            return false;
        }
        g_sig_ok = true;
        return true;
    }

    // ---- game operations -------------------------------------------------------------
    FEdgeCoordinate make_edge(int32_t x, int32_t y, uint8_t type)
    {
        FEdgeCoordinate e{};
        e.vtbl = reinterpret_cast<const void*>(g_base + kRvaEdgeVtbl);
        e.X = x;
        e.Y = y;
        e.Type = type;
        return e;
    }

    void refresh_grid(void* grid)
    {
        reinterpret_cast<void(__fastcall*)(void*)>(g_base + kRvaGridRefresh)(grid);
    }

    bool set_board(void* grid, const std::vector<const uint8_t*>& src)
    {
        const auto g = reinterpret_cast<uintptr_t>(grid);
        auto* active = reinterpret_cast<uint8_t*>(g + kGridActive);
        const uint8_t was_active = *active;
        *active = 1;
        for (int i = 0; i < 4; ++i)
        {
            const auto data = rd<uintptr_t>(g + kBoardOffs[i]);
            const int32_t num = rd<int32_t>(g + kBoardOffs[i] + 8);
            const int32_t stride = rd<int32_t>(g + kBoardStride[i]);
            if (!data || num <= 0 || stride <= 0) { *active = was_active; return false; }
            for (int32_t k = 0; k < num; ++k)
            {
                const auto now = reinterpret_cast<const uint8_t*>(data + static_cast<uintptr_t>(k) * kBoardElem[i]);
                const uint8_t* want = src[i] + static_cast<size_t>(k) * kBoardElem[i];
                if (std::memcmp(now, want, kBoardElem[i]) == 0) continue;
                if (i < 2)
                {
                    auto e = make_edge(k % stride, k / stride, static_cast<uint8_t>(i));
                    reinterpret_cast<void(__fastcall*)(void*, FEdgeCoordinate*, uint8_t, int32_t)>(
                        g_base + kRvaSetEdge)(grid, &e, *want, -1);
                }
                else
                {
                    FCellCoordinate c{};
                    c.vtbl = reinterpret_cast<const void*>(g_base + kRvaCellVtbl);
                    c.X = k % stride;
                    c.Y = k / stride;
                    int32_t v;
                    std::memcpy(&v, want, 4);
                    reinterpret_cast<void(__fastcall*)(void*, FCellCoordinate*, int32_t)>(
                        g_base + (i == 2 ? kRvaSetCellColor : kRvaSetCellRegion))(grid, &c, v);
                }
            }
            // The setters ignore cells outside the shape; keep the array exactly equal.
            std::memcpy(reinterpret_cast<void*>(data), src[i], static_cast<size_t>(num) * kBoardElem[i]);
        }
        *active = was_active;
        return true;
    }

    bool snapshot_grid(void* grid, std::vector<uint8_t>& out)
    {
        const auto g = reinterpret_cast<uintptr_t>(grid);
        int32_t counts[4]{};
        std::vector<uint8_t> body;
        for (int i = 0; i < 4; ++i)
        {
            const auto data = rd<uintptr_t>(g + kBoardOffs[i]);
            const int32_t num = rd<int32_t>(g + kBoardOffs[i] + 8);
            if (!data || num <= 0 || num > 1000000) return false;
            counts[i] = num;
            const size_t n = static_cast<size_t>(num) * kBoardElem[i];
            const size_t at = body.size();
            body.resize(at + n);
            std::memcpy(body.data() + at, reinterpret_cast<const void*>(data), n);
        }
        out.resize(kSnapHeader);
        std::memcpy(out.data(), "CPS1", 4);
        const uint32_t ver = kSnapVersion;
        const int32_t depth = history_depth(grid);
        std::memcpy(out.data() + 4, &ver, 4);
        std::memcpy(out.data() + 8, &depth, 4);
        std::memcpy(out.data() + 12, counts, 16);
        out.insert(out.end(), body.begin(), body.end());
        return true;
    }

    bool restore_grid(void* grid, const std::vector<uint8_t>& snap)
    {
        if (snap.size() < kSnapHeader || std::memcmp(snap.data(), "CPS1", 4) != 0) return false;
        uint32_t ver = 0;
        std::memcpy(&ver, snap.data() + 4, 4);
        if (ver != kSnapVersion) return false;
        int32_t counts[4]{};
        std::memcpy(counts, snap.data() + 12, 16);
        const auto g = reinterpret_cast<uintptr_t>(grid);
        size_t at = kSnapHeader;
        std::vector<const uint8_t*> src(4, nullptr);
        for (int i = 0; i < 4; ++i)
        {
            const int32_t live = rd<int32_t>(g + kBoardOffs[i] + 8);
            const size_t n = static_cast<size_t>(counts[i]) * kBoardElem[i];
            if (counts[i] != live || counts[i] <= 0 || at + n > snap.size()) return false;
            src[i] = snap.data() + at;
            at += n;
        }
        // Snapshot loads must not enter the undo history: undo belongs to real player moves,
        // and a restored board is handled as a checkpoint operation by the mod instead.
        // The refresh code sends entries to the redo stack when grid+0x3EA == 1; use that to
        // keep the undo stack (and its depth) untouched, then clear the redo stack again.
        auto* mode = reinterpret_cast<uint8_t*>(g + kHistoryMode);
        const uint8_t old_mode = *mode;
        *mode = 1;
        const bool ok = set_board(grid, src);
        if (ok) refresh_grid(grid);
        *mode = old_mode;
        reinterpret_cast<void(__fastcall*)(void*, int)>(g_base + kRvaClearUndoStack)(
            reinterpret_cast<void*>(g + kRedoStack), 0);
        return ok;
    }

    // Test-only helper: change the colour of one in-shape cell through the game's own setter.
    bool mutate_one_cell(void* grid, int32_t& oldColor, int32_t& newColor)
    {
        if (!g_sig_ok || !grid) return false;
        const auto g = reinterpret_cast<uintptr_t>(grid);
        const auto data = rd<uintptr_t>(g + kCellColors);
        const int32_t num = rd<int32_t>(g + kCellColors + 8);
        const int32_t stride = rd<int32_t>(g + kCellColorsStride);
        if (!data || num <= 0 || stride <= 0) return false;
        for (int32_t k = 0; k < num; ++k)
        {
            const int32_t cur = rd<int32_t>(data + static_cast<uintptr_t>(k) * 4);
            if (cur < 0) continue; // outside the puzzle shape
            oldColor = cur;
            newColor = cur == 1 ? 2 : 1;
            // Emulate a fresh player action: record into the undo stack, not the redo stack.
            *reinterpret_cast<uint8_t*>(g + kHistoryMode) = 0;
            FCellCoordinate c{};
            c.vtbl = reinterpret_cast<const void*>(g_base + kRvaCellVtbl);
            c.X = k % stride;
            c.Y = k / stride;
            reinterpret_cast<void(__fastcall*)(void*, FCellCoordinate*, int32_t)>(
                g_base + kRvaSetCellColor)(grid, &c, newColor);
            refresh_grid(grid);
            return true;
        }
        return false;
    }

    bool cube_ready(void* cube)
    {
        const auto ptr_at = [](uintptr_t a) { return rd<uintptr_t>(a); };
        const auto display = ptr_at(reinterpret_cast<uintptr_t>(cube) + kCubeDisplay);
        const auto inner = display ? ptr_at(display + 0x208) : 0;
        return inner && ptr_at(inner + 0x250) && ptr_at(inner + 0x248);
    }

    // ---- command processing ----------------------------------------------------------
    std::string process(const std::string& cmd)
    {
        char name[64]{};
        unsigned long long a = 0;
        long long b = 0, c = 0, d = 0;
        const int n = std::sscanf(cmd.c_str(), "%63s %llx %lld %lld %lld", name, &a, &b, &c, &d);

        if (std::strcmp(name, "init") == 0)
        {
            if (!game_init())
            {
                char buf[128];
                std::snprintf(buf, sizeof(buf), "ERR sig_mismatch rva=0x%llx", static_cast<unsigned long long>(g_bad_rva));
                return buf;
            }
            if (!g_undo_hook.installed)
            {
                const bool ok = install_inline_hook(g_undo_hook, g_base + kRvaGridUndo, 15,
                                                    reinterpret_cast<void*>(&undo_detour));
                if (!ok) return "ERR undo_hook_failed";
            }
            log_line("init ok base=0x%llx undo_hook=%p", static_cast<unsigned long long>(g_base), g_undo_hook.trampoline);
            return "OK sig=1 undo_hook=1";
        }
        if (std::strcmp(name, "ping") == 0) return "OK pong";
        if (!g_sig_ok) return "ERR not_initialized";
        if (std::strcmp(name, "poll") == 0)
        {
            return "OK undo_requests=" + std::to_string(g_tree_undo_requests.load(std::memory_order_acquire));
        }
        if (std::strcmp(name, "reset_requests") == 0)
        {
            g_tree_undo_requests.store(0, std::memory_order_release);
            return "OK";
        }

        if (n < 2) return "ERR usage";
        void* grid = reinterpret_cast<void*>(static_cast<uintptr_t>(a));

        if (std::strcmp(name, "snap") == 0)
        {
            if (!grid) return "ERR null_grid";
            std::vector<uint8_t> snap;
            if (!snapshot_grid(grid, snap)) return "ERR snap_failed";
            if (!write_file(g_resp_path, snap.data(), snap.size())) return "ERR write_resp";
            // Signal that resp.bin already contains the binary response.
            return std::string("\x01SNAP", 5);
        }
        if (std::strcmp(name, "depth") == 0)
        {
            if (!grid) return "ERR null_grid";
            return "OK depth=" + std::to_string(history_depth(grid));
        }
        if (std::strcmp(name, "mem") == 0)
        {
            // mem <addr_in_hex> <offset> <length>: diagnostic hex dump of live process memory.
            const auto addr = static_cast<uintptr_t>(a) + static_cast<intptr_t>(b);
            const int len = static_cast<int>(c);
            if (!addr || len <= 0 || len > 65536) return "ERR mem_args";
            static const char* digits = "0123456789abcdef";
            std::string hex;
            hex.reserve(static_cast<size_t>(len) * 2);
            for (int i = 0; i < len; ++i)
            {
                const uint8_t byte = rd<uint8_t>(addr + static_cast<uintptr_t>(i));
                hex.push_back(digits[byte >> 4]);
                hex.push_back(digits[byte & 15]);
            }
            return "HEX " + hex;
        }
        if (std::strcmp(name, "setundo") == 0)
        {
            g_tracked_grid.store(static_cast<uintptr_t>(a), std::memory_order_release);
            g_top_undo_depth.store(static_cast<int32_t>(b), std::memory_order_release);
            return "OK";
        }
        if (std::strcmp(name, "restore") == 0)
        {
            if (!grid) return "ERR null_grid";
            std::vector<uint8_t> snap;
            if (!read_file(g_in_path, snap)) return "ERR read_in";
            g_applying.store(true, std::memory_order_release);
            const bool ok = restore_grid(grid, snap);
            g_applying.store(false, std::memory_order_release);
            if (!ok) return "ERR restore_failed";
            return "OK restored depth=" + std::to_string(history_depth(grid));
        }
        if (std::strcmp(name, "enter") == 0)
        {
            void* cube = reinterpret_cast<void*>(static_cast<uintptr_t>(a));
            if (!cube) return "ERR null_cube";
            if (!cube_ready(cube)) return "ERR cube_not_ready";
            const uint8_t unlocked = rd<uint8_t>(reinterpret_cast<uintptr_t>(cube) + kCubeUnlocked);
            if (!unlocked) return "ERR locked";
            g_applying.store(true, std::memory_order_release);
            reinterpret_cast<void(__fastcall*)(void*)>(g_base + kRvaCubeEnter)(cube);
            g_applying.store(false, std::memory_order_release);
            return "OK entered";
        }
        if (std::strcmp(name, "mutate") == 0)
        {
            if (!grid) return "ERR null_grid";
            int32_t oldColor = -1, newColor = -1;
            g_applying.store(true, std::memory_order_release);
            const bool ok = mutate_one_cell(grid, oldColor, newColor);
            g_applying.store(false, std::memory_order_release);
            if (!ok) return "ERR mutate_failed";
            return "OK mutated " + std::to_string(oldColor) + "->" + std::to_string(newColor) +
                   " depth=" + std::to_string(history_depth(grid));
        }
        if (std::strcmp(name, "gameundo") == 0)
        {
            if (!grid) return "ERR null_grid";
            // Calls the (possibly hooked) grid undo entry, exactly like the game's Undo button.
            g_applying.store(false, std::memory_order_release);
            reinterpret_cast<void(__fastcall*)(void*)>(g_base + kRvaGridUndo)(grid);
            return "OK gameundo depth=" + std::to_string(history_depth(grid));
        }
        if (std::strcmp(name, "undo_steps") == 0)
        {
            // Undo the game's own history N times without tripping the checkpoint hook.
            if (!grid) return "ERR null_grid";
            const int count = static_cast<int>(b);
            if (count <= 0 || count > 100000) return "ERR undo_steps_args";
            g_applying.store(true, std::memory_order_release);
            for (int i = 0; i < count; ++i)
                reinterpret_cast<void(__fastcall*)(void*)>(g_base + kRvaGridUndo)(grid);
            g_applying.store(false, std::memory_order_release);
            return "OK undone=" + std::to_string(count) + " depth=" + std::to_string(history_depth(grid));
        }
        return "ERR unknown_command";
    }

    bool read_cmd(std::string& out)
    {
        out.clear();
        FILE* f = _wfopen(g_cmd_path.c_str(), L"rb");
        if (!f) return false;
        char buf[4096];
        const size_t n = std::fread(buf, 1, sizeof(buf), f);
        std::fclose(f);
        out.assign(buf, n);
        while (!out.empty() && (out.back() == '\r' || out.back() == '\n' || out.back() == ' ')) out.pop_back();
        return true;
    }
} // namespace

extern "C" __declspec(dllexport) int cp_run(void* /*lua_State*/)
{
    init_paths();
    std::string cmd;
    if (!read_cmd(cmd))
    {
        write_resp("ERR no_cmd");
        return 0;
    }
    std::string resp;
    try
    {
        resp = process(cmd);
    }
    catch (...)
    {
        resp = "ERR exception";
    }
    if (resp.rfind("\x01SNAP", 0) == 0)
    {
        // The binary snapshot was already written to resp.bin.
    }
    else
    {
        write_resp(resp);
    }
    return 0;
}

BOOL APIENTRY DllMain(HMODULE /*module*/, DWORD reason, LPVOID /*reserved*/)
{
    if (reason == DLL_PROCESS_ATTACH)
    {
        // Paths are resolved lazily from our own module address.
    }
    return TRUE;
}
