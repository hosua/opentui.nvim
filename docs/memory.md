# Memory

What a window costs, where it goes, what was changed and how to measure it again. Measured on Linux
x86_64, bun 1.4.5, Neovim 0.12.6, a 120x40 window, 2026-12-07.

## How to read the numbers

- Every window is one process of `opentui-nvim` (`host` for lists, dialogs, tables, trees, tabs and previews; `app` for `ui.app`).
- **RSS** is everything resident. **Anonymous** is what only this process owns (heap, buffers). The rest of RSS is pages of the executable itself, which every window shares and the kernel can drop.
- A bare compiled Bun script is 30 MB RSS (3.5 MB anonymous). That is the floor under any OpenTUI window.
- Runs are 3 unless stated. "Peak" is the highest RSS sampled every 50 ms from `ui.*` to 4 s after the first frame; "settled" is the RSS at the end.

## Where a window's memory goes

- Idle two-row list, before: RSS 109 MB = 67 MB executable pages (31 MB code, 20 MB data, 6 MB read-only, shared libraries) + 42 MB anonymous.
- The 42 MB: JavaScriptCore heap 13 MB used (16 MB reserved), Zig renderer and Yoga buffers, the allocator's arenas, JIT code (1.6 MB), `mdream`'s WASM instance (~7 MB, now lazy).
- `@opentui/core` alone is +21 MB RSS over a bare Bun script (14 MB anonymous). `@opentui/react` and the library are about +10 MB more. This is the part nobody here can shrink.
- Rows cost little once collected: a 5000-row list is +2.4 MB of live JS heap after a full GC (0.5 KB per row). The rest of a big list's footprint is garbage waiting for the next collection (settled 118 MB, 105 MB after `Bun.gc(true)`) and the allocator not giving pages back.
- A markdown viewer (`md view`) of 3000 paragraphs was 157 MB (92 MB anonymous) before `MdView` mounted only the part of the page in view (below); now ~107 MB. It does not grow while idle (30 s, drained and undrained terminal).

## Build variants (idle two-row list, 3 runs, whole process RSS)

| build | binary | first frame | peak | settled | anonymous |
|---|---|---|---|---|---|
| before (`main` at f5bdbe4) | 136 MB | 152-179 ms | 118.0 MB | 109.4 MB | 42.3 MB |
| + `mdream` and `runtime.ts` loaded on first use | 136 MB | 152 ms | 106.0 MB | 102.6 MB | 36.8 MB |
| **default now** (+ minify, bytecode) | 150 MB | 55 ms | 99.0 MB | 96.5 MB | 31.8 MB |
| `OPENTUI_NVIM_DEBUG=1` (lazy only) | 136 MB | 169 ms | 106.5 MB | 102.5 MB | 36.7 MB |
| slim (default since 2026-12-08) | 116 MB | 51 ms | 88.8 MB | 86.6 MB | 26.2 MB |

`ui.app` (the hello app): before 120.5 / 110.1 MB peak / settled, default now 98.6 / 96.4, slim 89.5 / 87.1.

Larger lists (peak / settled, MB): 500 rows 130.0 / 119.2 before, 116.6 / 104.0 default, 105.4 / 96.4 slim; 5000 rows with 200 `j` presses and a search, 6 runs: 156.7 / 133.2 before, 134.9 / 117.7 default, 124.8 / 106.2 slim. The spread between runs for 5000 rows is large (settled 111 to 125 MB for the default) because it depends on when the collector runs.

## Knobs tried

| knob | result |
|---|---|
| `--smol` (as the executable's `execArgv`) | no change on a small list (109.1 vs 109.4 MB); worse on 5000 rows (130.8 vs 125.7 MB settled). Not used. |
| `BUN_JSC_numberOfGCMarkers=1` | no change on a small list (95.4 vs 95.7 MB), 186 MB on 5000 rows. Not used. |
| `BUN_JSC_useConcurrentGC=0` with one marker | -1.5 MB small, 113.6 vs 117.2 MB at 5000 rows, but peak 145.8 MB. Not used. |
| `MIMALLOC_PURGE_DELAY=0` | no change small, +6 MB settled at 5000 rows. Not used. |
| `--minify` alone | -5 MB settled, no startup change. |
| `--bytecode` alone | -6 MB settled, first frame 170 -> 57 ms. |
| minify + bytecode | -7 MB settled, first frame 55 ms (**used**; identifiers kept so stack traces stay readable). |
| `bytecodeDepth`, `bytecodeOrder`, `jitPolicy` | not tried: bytecode is already 3x faster to the first frame, and a profile needs a representative run to be recorded. |
| lazy `mdream` and `runtime.ts` | -7 MB (**used**). |
| drop Solid, three.js, WebGPU, QR, SSH from the bundle | -9 MB, 34 MB smaller file (the default since 2026-12-08; **`make build-full`** keeps them). |
| `madvise(MADV_PAGEOUT)` on the executable after start-up | not done: it would hide 60 MB of shared, clean pages from RSS without freeing anything another window does not already share. |

The default build keeps all packages because `DECISIONS.md` promises them. No owned plugin imports Solid, three.js, WebGPU, QR codes or SSH.

## What a window leaves behind in Neovim

Open, wait for the first frame, close, repeat in one Neovim; Lua heap after two full collections, KB of growth per window.

| window | before (windows 1-50) | after (windows 1-50) | after (windows 25-150) |
|---|---|---|---|
| list | +19.7 | +4.3 | +0.4 |
| confirm | +11.5 | +5.0 | +0.5 |
| input | +9.8 | +3.7 | +0.6 |
| form | +11.5 | +3.9 | +0.3 |
| table | +16.9 | +4.5 | +0.6 |
| tree | +18.4 | +4.4 | +0.3 |
| preview | +14.6 | +4.2 | +0.5 |
| tabs | +31.4 | +6.8 | +0.8 |
| app | +10.4 | +4.2 | +0.4 |

- The first windows also load modules, so the "after" growth over windows 1-50 is mostly warm-up. Before the fix the growth did not stop: list +16.0 and tabs +25.2 per window between windows 50 and 300 (list 2.3 MB -> 7.3 MB, tabs 2.4 MB -> 10.2 MB, Neovim RSS 21 -> 33 and 40 MB).
- Nothing else is left: loaded buffers (1 -> 1), windows (1 -> 1), sessions (0), terminal buffers (0), autocommands (+3, once, from the first window), temp files (0). One finished job channel stays listed by `nvim_list_chans()` until the next job replaces it.
- A terminal buffer does not grow while a window redraws: 20 000 key presses on a 5000-row list left it at 36 lines (the app uses the alternate screen) and Neovim's RSS +0.3 MB.
- Cause of the Lua heap growth: Neovim 0.12.6 keeps a registry reference to every Lua `on_exit` it is given by `jobstart` and never releases it (reproduced in a bare Neovim with `jobstart({"true"}, { on_exit = ... })`: 0.65 references per job, 2 per job with `on_stdout`). The closure held the whole window. See `term.lua` (`on_exit_of`).
- `ui.toast` and `ui.notice` left five autocommands each until the next cursor move; they are in an augroup deleted with the window now.

## Neovim's heap after a window closes (2026-12-08, `heap.lua`)

A closed window used to leave +30 to +60 MiB in the Neovim server (devdocs viewer, manager, lookup; `memprobe` whole-tree RSS after the last close minus the baseline) while the plugin's Lua heap read 8 -> 11 MiB. Two things hid in it.

- **Compiled traces keep tables alive.** LuaJIT records the tables a hot loop ran on as GC constants of the trace. A plugin that builds an index with one loop (devdocs: 49 730 entries grouped by type) keeps all of it, +11 to +17 MiB of Lua heap, after it dropped every reference and after any number of `collectgarbage("collect")`; `jit.off()` or `jit.flush()` frees it. The same shape in 20 lines: 50 000 small tables grouped in one loop stay +12.9 MiB, 0.0 after `jit.flush()` (`heap_spec.lua` keeps this as a test).
- **glibc keeps free chunks below a live one.** `malloc_trim(0)` hands those pages back. 20 000 chunks of 2 KB freed below a live one: `RssAnon` stays at +40 MiB after `free()`, drops by 40 MiB after the trim (`heap_spec.lua`). In devdocs windows it returned 5 to 21 MiB (the viewer over five docsets: 69.1 -> 48.1 MiB anonymous in the server).

`opentui.heap` does both, 300 ms after the last window closed (`Session:teardown` asks, a second close within the delay moves it back): `jit.flush()`, a full collection, `malloc_trim(0)`. glibc on Linux only (`ffi.C.malloc_trim` probed in a `pcall`); nothing happens on musl, macOS or Windows. `setup { trim_heap = false }` turns it off. The flush throws away compiled code: it is recorded again when a loop gets hot, a few ms of interpreter time.

What it does not return: LuaJIT's own allocator (its segments are separate from glibc's `mallinfo2` arena; a bare Neovim that builds and drops three 50k-entry indexes three times keeps +17 to +20 MiB of anonymous memory with 1.2 MiB of Lua heap live, +4.5 with `jit.off()`, and neither `malloc_trim`, full collections nor `jit.flush()` shrink it; it plateaus at about the size of the largest index built). A plugin that wants its server back to the baseline must not build a big table in Neovim.

## What the message takeover leaves in Neovim (2026-12-08, `perf/memory-3`)

`memprobe` on the config's `opentui-messages` scenario (a burst of 500 `vim.notify`, a long echo, `:messages`, `:hi`, `:ls`, `ui.select`, `ui.input`, `confirm`; 3 runs x 5 iterations, whole-tree RSS over the baseline, bun 1.4.5): the server kept +20 MB after everything was closed while its Lua heap read 7.9 -> 9.0 MB. The 24 K "per entry" was not history: a message that is not waiting for a key is dropped at the next tick (`drop_stale`), so nothing piles up, and the 1000-entry cap only bounds one tick. It was **garbage that Neovim's allocator kept**: LuaJIT's allocator holds the segments a burst grew to (anonymous 19 -> 36 MB with 8 MB of live Lua), and neither a full collection, `jit.flush()` nor `malloc_trim` shrinks them (`glibc used` was 4 to 8 MB of it). Setting `collectgarbage("setpause", 105)` for the run removed the growth, which is how the garbage was found; the fix is to make less of it.

| what | before | after |
|---|---|---|
| `:hi` (pager), Lua garbage with the collector stopped | 16.0 MB (19.2 on the second open) | 7.4 MB (8.5) |
| of which `M.layers` | 8.0 MB | 1.3 MB |
| `vim.notify(WARN)`, garbage per message in a burst of 100 | 61 KB | 36 KB (26 KB of it is `popup.float.toast`) |
| `opentui-messages`, after close (3 runs) | +20.5, +20.3, +20.8 MB | +12.8, +14.3, +14.4 MB |
| `opentui-messages`, nvim peak | +21.9 MB | +15.5 MB |

- `model.wrap` made three tables a character for every row, even a row that fits: a row that fits is only joined now. `model.rows_of` used `vim.split` (a table and two closures a segment); `msg_show` deep-copied every chunk of the message (never changed afterwards). `layers` built all the pager's lines and spans just to learn its width (`width_of` now), and the pager copied each span with `tbl_extend`.
- A new toast read and wrote every open toast of its corner (`nvim_win_get_config` twice and `nvim_win_set_config` once each, in a loop that runs again for every closed toast). The size is read once now and only a toast that moved is written.
- The pager is not a session, so closing it never asked `heap.lua` for the trim; it does now.
- Specs: `messages_model_spec.lua` (allocation budgets with the collector stopped, equivalence with the old cell walk, `width_of`), `notify_spec.lua` (a new toast writes no other toast), `messages_spec.lua` (pager close asks for the trim).

What a core window leaves in Neovim itself, measured with marks after each close (`opentui-demo`: list, confirm, input, form, tabs, table, tree, preview, app, twice; anonymous memory of the server after two collections): +1.2 MB after the first list (modules, a terminal buffer), +1.4 MB after the first preview, +0.0 to +0.2 MB for every other window, nothing more in the second round. All of `opentui.*` and `popup.*` is 640 KB of live Lua. A list open + close in a warm Neovim allocates 0.2 MB. The 13 to 57 MB the plugins' scenarios keep come from the plugins (their modules and indexes) and from bursts like the one above, not from the windows.

Found and not fixed:

- `popup.highlights.apply()` allocates 20.8 KB per call and runs for every `popup.float.toast` and `float.open` (popup.nvim; a guard on an unchanged theme would remove most of a toast's garbage). `popup.float.open` of the 3000-row pager is another ~3 MB.
- The preview pane costs +12 to +15 MB of anonymous memory in the window process after the first few tab switches (tabs-switch 102.8 MB child peak, with a right pane 117.5, with a bottom pane 114.5; the same with a preview that never answers, so it is the pane, not its content), then stays flat (+2 MB over 40 more switches). The JavaScript heap is 11 -> 13 MB; the rest is mimalloc (+9.7 MB of one 32 MB region) and JIT code (+1.6 MB). `Bun.shrink()` after `Bun.gc(true)` and `malloc_trim` after the switches returned 0.0 MB, so it is live or not purgeable from outside.
- A row is a box and a text with a native text buffer: 54 to 126 KB a row in `testRender` (`@opentui/core` 0.9.12), 13 KB when all rows are spans of one text. In the real window one text for the rows of `Widget` saved 1.2 MB of 102.8 (22 rows, 3 runs: 102.8 vs 104.0), so it was not kept.

## A window's process and its Neovim

10 runs per cell, survivors counted 6 s after the trigger, list and app windows.

| trigger | before | after |
|---|---|---|
| user presses `q` | 0 / 20 | 0 / 20 |
| float closed with `nvim_win_close` | 0 / 20 | 0 / 20 |
| terminal buffer wiped | 0 / 20 | 0 / 20 |
| `handle:close()` | 0 / 20 | 0 / 20 |
| `:qa!` | 0 / 20 | 0 / 20 |
| Neovim SIGKILL | 0 / 20 | 0 / 20 |
| Neovim SIGKILL with SIGHUP ignored (`nohup`) | 0 / 20 | 0 / 20 |
| Neovim SIGTERM | 0 / 20 | 0 / 20 |
| app throws in a timer, or calls `process.exit(3)` | 0 / 10 | 0 / 10 |
| **Neovim closes the RPC channel, pty stays open** | **20 / 20** | 0 / 20 |

- A killed Neovim ends its windows through the pty (hang-up, and reads fail), also with SIGHUP ignored, so the "orphaned viewer" case was not a missing exit path: pid 784695 had a live parent, an `nvim --embed` server that never exited.
- The one gap was the RPC channel: the read loop ended without telling anyone ("the app is on its own"), and the window kept drawing and answering no key. `rpc.ts` now calls `onDisconnect`, and `host` and `app` restore the terminal and exit with code 1 within 50 ms.

## A window under input (2026-12-08)

A window kept open and used grew by 10-13 MiB a minute (session-mgr, the git-gud home and diff, the devdocs list, 3-minute runs; a devdocs viewer left open for two days reached 1.37 GB). The JavaScript heap stayed at 11-12 MiB and `heapStats` object counts did not move; an idle window did not grow. After a full GC the anonymous memory was still rising, ~35 KiB for each key press, whether or not the key did anything visible.

- **Cause: React's performance tracks.** The compiled binary carries React's development build (`NODE_ENV` is not set when `bun build --compile` runs, and the runtime check is decided at build time). In development `react-reconciler` reports each component render, update and commit with `performance.measure(..., { detail })` and `console.timeStamp`. Bun keeps every `PerformanceMeasure` for ever (`performance.getEntries().length` grew by one `Update` entry per key press in a tree whose components did not re-render, and by one per re-rendered component on top of that), and each has a `detail` object with arrays and strings in native memory. A function component per row (`Line`) is what makes it ~40 entries a key. Found by bisecting: bare Bun stdin and `createCliRenderer` alone were flat; one React tree with 38 `<text>` children flat; the same tree with the rows in a function component grew 35 KiB a key; `NODE_ENV=production` at build time, `Error.stackTraceLimit = 0` (no effect) and `console.timeStamp = undefined` (flat) told them apart.
- **Fix: `src/no_user_timing.ts`**, the first import of `main.tsx`, sets `console.timeStamp` to `undefined` before React loads. React decides `supportsUserTiming` once, when `react-reconciler` is first evaluated, and then makes no entries. Plugin apps loaded by `run` and `app` share the same React, so they are covered.
- **Not done: a production React build.** `NODE_ENV=production` at build time was flat too, but React's production build has no `act`, which `@opentui/react/test-utils` (the `--script` driver behind the docs and the frame tests) needs, and the dev-only `jsxDEV` of a plugin's `tsx` is not exported either. Taking the timing off keeps the driver and every plugin app as they were.
- **GC pacing (`src/gc_pace.ts`).** After the leak was gone a window under input still swung between ~100 and ~165 MiB RSS: redraws leave native memory that dies with its JS owner, and JavaScriptCore only collects when the JS heap grows. `Bun.gc(false)` every 1 s or 5 s changed nothing; `Bun.gc(true)` every 2 s held the RSS at ~107 MiB and costs 2-9 ms (median 5.5) on this heap. The pacer checks once a second and does a full collection only when the RSS is 12 MiB above what it was after the last one, so an idle window never collects (idle list, 90 s: RSS 88 -> 81 MiB, no collections).
- `ts/test/key_growth.test.ts` runs the real binary in a terminal of its own (a host list and an app), presses `j`/`k` 400 + 1200 times and compares the anonymous memory after a full GC (`OPENTUI_NVIM_MEMLOG`). Budget 12 MiB. Unfixed binary: +49.8 and +54.8 MiB; fixed: see the PR.

Standalone host list, 200 rows, `j`/`k` at 10 keys/s, RSS and anonymous memory after a full GC (one run each, anonymous is what grows):

| build | 0 s | 60 s | 120 s | 180 s |
|---|---|---|---|---|
| before (main at 336a1e5), 50 keys/s, 40 s | 30 | 76 (20 s) | 122 (40 s) | |
| timing off | 30 | 39 | 39 | 40 |
| timing off + pacer (RSS before / after GC) | 88 / 88 | 109 / 100 | 107 / 98 | |

## Measure again

- `OPENTUI_NVIM_MEMLOG=/tmp/mem.jsonl` in the environment of Neovim, then `kill -USR2 <host pid>`: one JSON line with `process.memoryUsage()`, JavaScriptCore's `heapStats` and `smaps_rollup`.
- `make integration` runs `tests/integration/lifecycle_spec.lua`: the exit cases above, 40 open/close cycles of a list, a confirm and an app (no buffer, window, session, autocommand or file left; Lua heap within 100 KB over 30 cycles), and a budget for an idle list (anonymous <= 40 MB, RSS <= 115 MB).
- `smaps_rollup` fields: `Rss`, `Anonymous`, `Pss` (shared pages split between the processes that map them).

## The markdown viewer (`MdView`, `md view`)

2026-12-08, bun 1.4.5, a 120x40 terminal in a private tmux, whole process tree RSS sampled every 20 ms, 3 runs per cell. "Peak" is the highest sample from start to the end of the key sequence; "settled" is 4 s after the last key. The keys: `G`, `gg`, 15 x `^f`, `500j`, a search that finds nothing, `G`, `gg`.

| page | before peak / settled | now peak / settled | first frame |
|---|---|---|---|
| 3000 paragraphs (419 KB) | 172.8 to 175.1 / 150.7 to 151.6 MB | 108.6 to 111.4 / 106.7 to 107.4 MB | 160 ms, 135 to 260 ms |
| 2.4 MB (the ansible module index, 10 069 lines) | 1015.8 to 1019.7 / 877.7 to 883.5 MB | 149.9 to 150.8 / 143.6 to 144.9 MB | 930 to 1070 ms, 740 to 790 ms |

- The floor for `md view` is a tiny file with one code block: 112.6 to 117.7 MB settled (the tree-sitter worker and the markdown engine are loaded). The 3000-paragraph page is at that floor; the 2.4 MB page is ~30 MB over it.
- Idle CPU of `md view` (5 s, 3000 paragraphs): 12 clock ticks before (a 200 ms re-render timer), 1 now.
- The devdocs viewer (`devdocs-viewer-*` scenarios in the config repo's memprobe, whole tree incl. Neovim, 3 runs): the ansible module index with the default 256 KB cut 207 to 209 -> 160 to 164 MB peak; the same page uncut (`view.max_page_kb = 0`) 679 to 696 -> 197 to 202 MB; the 4.8 MB `info_v2` page (one 844-row table) uncut 237 to 247 -> 235 to 240 MB. The viewer app process alone (child peak): 183 -> 138 MB, 668 -> 175 MB, 214 -> 207 MB. A small page (bash manual) is 132 MB there: that is the app's own floor (index tree, tree-sitter, markdown engine), not the page.

### Where the page cost went

- `<markdown>` builds one renderable (with its native text buffer and layout node) for every block of the content: ~150 to 200 bytes of RSS per source byte, none of it released until the whole page is. The page now goes through `md_chunks.ts` (cut at places the parser cannot tell apart: before a column-0 top-level block after a blank line outside fenced code and raw HTML, and between the items of a tight bullet list) and `md_layout.ts`.
- Each chunk is measured once, by a `MarkdownRenderable` in a detached box and the core's `NativeScene.measureSnapshot` (a synchronous layout, 0.9 ms for 200 blocks). Its rows, heading rows and each block's source and row are kept; the renderables are destroyed. The view mounts the chunks within one screen of the scroll position and puts empty boxes of the measured height around them, so rows, `scrollTop`, `headings()`, search and link targets are the numbers the whole page gave (`test/mdview_virtual.test.tsx` compares frames at eight scroll rows with a plain `<markdown>`; 1800 real pages gave the same height and heading rows chunked and whole).
- The measure is refused while the last frame is being written (`OutputBusy`); the view then keeps what it shows and measures again 8 ms later.
- While measuring, a collection runs every 8 KB of source (32 KB until 2026-12-08, see the next section): without it the 2.4 MB page peaked at 354 MB (290 MB anonymous) from garbage waiting for the collector, with it 150 MB. A second delayed collection and `MIMALLOC_PURGE_DELAY` did not lower the settled level (146 vs 139 to 145 MB), so neither is used.
- What a chunked page cannot split: one block. A 4.8 MB table (or code block) is one chunk; the viewer holds all of it while it is near the view.
- The 200 ms re-render timer is gone: the page's scroll position comes from the scrollbox's change event.

### What `MdView` holds, and what a collection every 8 KB changed (2026-12-08, `perf/mdview-memory`)

Measured in one process (`bun test`, a 158x44 renderer, the config repo's markdown-tuiview fixture: 2484 lines, 78 KB, 94 chunks), anonymous memory after 30 `^d` presses; and in the real windows with memprobe (whole run: 3 runs x 5 iterations, child = the `opentui-nvim` app process, peak and anonymous at the peak).

| | before | now |
|---|---|---|
| in-process, keys in a burst | 92 to 96 MB | 86 to 88 MB |
| in-process, 120 ms between keys | 68 to 69 MB | 63 to 65 MB |
| markdown-tuiview scenario, child peak (anon) | 156.2 MB (89.7) | 139.0 MB (74.8) |
| devdocs viewer, `openjdk~25 Arrays`, child peak (anon) | 187.9 MB (123.3) | 182.4 MB (117.1) |

- **What the view keeps per page is small.** The chunks' source (one reference each), one number per chunk, the headings, and each block's source (`raw` is a slice of the chunk, not a copy) come to well under 1 MB for the 2.4 MB page and are not what a page costs. Nothing else is kept: no parse tree, no token arrays, no per-block highlighter. Mounted chunks are at most about 12 of them (a screen of margin each way).
- **What a page costs is native memory made while measuring and mounting, not the page.** Starting the same fixture with 300, 620, 1250, 2484 and 4968 lines gave 70, 80, 85, 85 and 99 MB anonymous (child of a bare app: 25 MB): about 45 MB for any page with headings, lists, tables and code, then 3 MB per 1000 lines. The 45 MB is the markdown engine's first use (the JIT's optimizing tiers are 15 to 18 MB of it: with `BUN_JSC_useDFGJIT=0 BUN_JSC_useFTLJIT=0` the same run is 65 MB, but measuring is twice as slow; with `BUN_JSC_useFTLJIT=0` alone it is 3 MB less and as fast), the tree-sitter worker (14 to 18 MB the first time a code block is mounted; a page with no fence never starts it, and measuring never does), and garbage waiting for the collector.
- **The garbage is what changed.** Measuring a chunk and mounting one leave renderables, strings and native text buffers behind. A collection every 32 KB left 8 MB of that at the peak; every 8 KB and once after the measurer is destroyed takes it back (every 4 KB changed nothing, every 1 KB took 1 MB more at twice the measuring time). A chunk that scrolls out of the mounted window does the same, so 150 ms after the mounted chunks stop changing the view collects once (a burst of keys re-arms the timer, so it collects once at the end of the burst).
- **Tried, not kept.** A smaller mount margin (half a screen: -3 MB; a `^f` would land on blank spacers for a frame). Destroying the tree-sitter worker while no code is mounted: not built, because the worker would be started again by every code block that scrolls into view and the peak would not move.
- **Left.** The tree-sitter worker and the JIT's optimizing tiers, 30 MB together, are the core's and Bun's, not the viewer's. The viewer's floor is the 88 MB bare app plus them plus ~25 MB for the markdown engine's first use: about 135 to 140 MB child, so under 100 MB for the whole window is not reachable by this route. A page is one chunk per block that cannot be cut (a 4.8 MB table).
- **The first `G` that stops short** (devdocs' tests press `G` twice) does not reproduce here: on a 2484-line page and a 3000-paragraph page, `G` pressed after one render and after three lands on the same last row (`scrollTop` 3055 and 8971) every time. The cause is not known; not changed.

## Stacked windows (`parent`)

- A second window over a screen was a second process: git-gud Home + its palette peaked at +232M over the editor, nvim-proc-mgr's table + kill confirm at +225M.
- With `parent = handle | true` the window is an overlay of the parent's process (see [stacked windows](api/stacked-windows.md)): one process, so one floor. Numbers are in the pull request that added it.
