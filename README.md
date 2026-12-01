# opentui.nvim

The one shared [OpenTUI](https://opentui.com) base for every OpenTUI-based Neovim plugin. A plugin does not bundle its own copy of the framework: it ships a small app file, and this plugin supplies the runtime, the colors, the key handling and the windows.

- **`bin/opentui-nvim`**: a compiled [Bun](https://bun.sh) binary with OpenTUI (core, react, solid, keymap, qrcode, ssh, three), `mdream`, a markdown viewer and an HTML to markdown converter inside.
- **`opentui-nvim` (TypeScript library)**: palette, vim-like navigation, key legend, settings store and React components, importable by plugin apps.
- **`require("opentui")` (Lua)**: builds the binary, runs it, and opens its UIs in a `popup.nvim` float.

## Install

Private repo: lazy.nvim loads the local checkout, and only clones from GitHub (which needs `gh auth setup-git`) when the checkout is missing. Needs Neovim >= 0.11, [bun](https://bun.sh) to build the binary, and `popup.nvim` at commit `e078ff7` or later (older copies lack `popup.legend.footer`; `:checkhealth opentui` and `:OpenTUI md` say so instead of crashing).

```lua
-- lua/configs/lazy.lua
dev = { path = "~/dev", fallback = true },

-- lua/plugins/opentui.lua
return {
  {
    "hosua/opentui.nvim",
    dev = true,
    cmd = { "OpenTUI" },
    build = "make build",
    dependencies = { "hosua/popup.nvim", "nvim-lua/plenary.nvim" },
    opts = {},
  },
}
```

The binary is built on install and update (`build = "make build"`). If it is missing or older than `ts/`, the first `open()` rebuilds it and says why.

## Commands

| Command | What it does |
|---|---|
| `:OpenTUI build` | Build `bin/opentui-nvim` now. |
| `:OpenTUI modules` | Import every bundled package inside the binary and report. |
| `:OpenTUI md {file}` | View a markdown file in a float. |

## Lua API

```lua
local opentui = require "opentui"

opentui.bin()                          -- path of the binary
opentui.ensure(function(ok) end)       -- build if missing or stale, then call back
opentui.argv("md view", { file = f })  -- pure: { "md", "view", "--file=<f>" }
local md, err = opentui.run(opentui.argv("html2md", { file = "page.html", main = true }))
opentui.open(opentui.argv("md view", { file = f, title = "Notes" }), {
  title = "Notes",
  on_exit = function(code) end,
})
```

| Function | Notes |
|---|---|
| `setup(opts)` | Optional. See Configuration. |
| `argv(subcmd, flags)` | Pure. A string/number flag becomes `--name=value`, `true` becomes `--name`, `false`/`nil` is dropped, a list repeats the flag. `flags._` are positionals after the subcommand, `flags["--"]` is the list the app receives after `--`. |
| `run(args, opts)` | Non-UI commands. Blocks and returns `stdout, nil` or `nil, err`; with `opts.on_done(stdout, err)` it returns at once. `opts.stdin`, `opts.timeout` (ms). |
| `open(args, opts)` | UI commands in a floating terminal. Builds first if needed. `opts.title`, `opts.legend` (entries `{ key, desc }` for the border), `opts.on_exit(code)`. `md` gets its legend in the border and `--no-legend` inside. |
| `ensure(cb)`, `bin()` | See above. |

The float follows the window template: centered title in the top border, one-line key legend in the bottom border (never clipped), theme-linked groups only.

## The binary

```text
opentui-nvim run <entry> [-- args...]    load a plugin app (.ts/.tsx) at runtime
opentui-nvim html2md [--url|--file|-]    HTML to markdown (mdream)
opentui-nvim md view [--file|--url|-]    vim-like markdown viewer
opentui-nvim modules [--json]            import every bundled package, print ok/fail
opentui-nvim version
```

Exit codes: `0` ok, `1` runtime failure, `2` bad usage. `--help` works on every command.

`md view` keys: `j k`, `gg G`, `^d ^u`, `^f ^b`, `/` `n` `N`, `q`/`Esc`, and counts (`5j`, `12G`). Nothing else is bound (no arrows, PageUp/PageDown, Home/End); the border legend lists exactly these, and `ts/test/legend_sync.test.ts` fails when they drift. URLs are fetched, converted with mdream and cached in `--cache DIR`.

`--url` (html2md and md view) fails with exit `1` and one line, `opentui-nvim: could not fetch <url>: <reason>`, for a non-2xx status, a network error, or a redirect to another host, so a caller can tell a missing page by exit code. `--redirects=same-origin` (default) follows redirects on the same host only, `any` follows all, `none` follows none.

### Writing a plugin app for `run`

The entry is an ordinary `.tsx` file. Its top level starts the app, like a `bun run` script, and `process.argv.slice(2)` is the list after `--`. An entry may instead `export function main(args)`; a returned number is the exit code. It needs no `node_modules`: these specifiers come from the binary.

- `@opentui/core`, `@opentui/core/testing`, `@opentui/react`, `react`, `react/jsx-runtime`
- `@opentui/keymap` (and `/extras`, `/addons`, `/html`, `/opentui`, `/react`, `/solid`, ...), `@opentui/qrcode`, `@opentui/ssh`, `@opentui/three`, `three`, `three/webgpu`, `three/tsl`, `bun-webgpu`
- `mdream` (WASM build), `solid-js`, `solid-js/store`
- `opentui-nvim` and one subpath per module: `opentui-nvim/ui`, `/colors`, `/palette`, `/nav`, `/legend`, `/rows`, `/keys`, `/options`, `/settings`, `/truecolor`, `/fuzzy`, `/history`, `/layout`

```tsx
import { createCliRenderer } from "@opentui/core";
import { createRoot } from "@opentui/react";
import { NAV, useListNav, Legend } from "opentui-nvim";

function App() { /* ... */ }
createRoot(await createCliRenderer({ exitOnCtrlC: false })).render(<App />);
```

Solid apps must be precompiled (see `DECISIONS.md`).

### A legend that follows the app's mode

The window template wants every key the app handles in the float's bottom border, and an app's keys change per mode. `open()` sets `$OPENTUI_NVIM_LEGEND` to a temp file; the app appends one JSON line per change (a list of `[key, desc]` pairs, or `{"legend": [...]}`) and the float's footer follows within about 150 ms (the window widens to fit it). From TypeScript:

```tsx
import { publishLegend, usePublishLegend } from "opentui-nvim";
publishLegend([["j/k", "move"], ["esc", "back"]]);   // any time
usePublishLegend(modeLegend);                          // or a hook that re-publishes on change
```

Outside an nvim float the call does nothing. An app that publishes needs no legend of its own inside the window.

### Developing a plugin

Runtime comes from the binary; typecheck and unit tests run against the library source in this checkout. Do these four things in the plugin's TS directory (say `tui/`):

1. `package.json` `devDependencies`, pinned to the versions in `ts/package.json`: `@opentui/core`, `@opentui/react`, `react`, `@types/react`, `@types/bun`, `typescript`. Run `bun install`.
2. `tsconfig.json`: `{ "extends": "../../opentui.nvim/ts/tsconfig.plugin.json", "include": ["src", "test"] }` (adjust the relative path). It maps `opentui-nvim` and every `opentui-nvim/<module>` (`.ts` and `.tsx`) to `ts/src/lib`.
3. `bunfig.toml` (this one makes component tests work):

   ```toml
   [test]
   preload = ["../../opentui.nvim/ts/preload.ts"]
   ```

   Without it, a test that renders a component using `usePublishLegend`, `useListNav` or any hook from `opentui-nvim/ui` fails with "resolveDispatcher() is null": the library files would load their own copy of React and `@opentui/react` from this checkout's `node_modules` next to yours. `preload.ts` rewrites the imports of the library's own files (`react`, `@opentui/react`, ...) to the copy your plugin resolves, so there is one of each, as there is in the binary. Run `bun test` from the plugin's TS directory (or set `OPENTUI_NVIM_PLUGIN_ROOT`). If your tests also run scripts with `bun run`, add the same line under a top-level `preload = [...]`.
4. Render with `@opentui/react/test-utils` (`testRender`) and wrap in `act`, as in `ts/test/fixtures/plugin/widget.plugin-test.tsx`, a component test using `usePublishLegend` and `useListNav` that `ts/test/plugin_react.test.ts` runs in a throwaway plugin directory outside this checkout (and shows failing without step 3).

The plugin's `Makefile` can `include scripts/tui-test.mk`.

## Library (`opentui-nvim`)

| Module | Exports |
|---|---|
| `colors` | One named variable per hex (`slate900`, `blue400`, ...). The only place hex literals live. |
| `palette` | `C`, `CATEGORY_COLORS`, `modeColor`, `levelColor`, built from `colors`. |
| `truecolor` | `detectTruecolor`, `resolveTruecolor`, `settingsPath(app, env)`, `nearest256`, `paint`. |
| `settings` | `loadSettings(app, schema)`, `saveSettings(app, obj)`: validated JSON in the nvim state dir. |
| `options` | `OptionRow`, `TRUECOLOR_ROW`, `cycle`. |
| `keys` | `keyName(event)`: OpenTUI key event to `j`, `C-d`, `return`, `S-tab`. |
| `nav` | `initNav`, `navKey`: the vim list state machine (`j k gg G`, counts, `^d ^u ^f ^b`, `/ n N`). |
| `legend` | `LegendItem`, `NAV`, `PICKER`, `INPUT`, `YES_NO`, `OPTIONS`, `ANY_KEY`, `cellWidth`, `grid`. |
| `rows` | `Seg`, `Row`, `clip`, `fit`, `pad`, `width`, `rowText`, `paneHeader`, `legendRows`. |
| `layout` | `Size`, `clamp`, `scrollTop`, `tooSmall`. |
| `fuzzy`, `history` | `score`, `rank`; generic undo/redo (`start`, `commit`, `undo`, `redo`). |
| `ui` | `Line`, `Rows`, `PaneHeader`, `Legend`, `Popup`, `TooSmall`, `useListNav`. |

## Configuration

Every option, with its default:

```lua
require("opentui").setup {
  -- Path of the compiled binary. nil = <plugin>/bin/opentui-nvim.
  bin = nil,
  -- Rebuild (make build) when the binary is missing or older than the TS sources.
  auto_build = true,
  notify = true,
  -- Size of the floating terminal, as a share of the editor (<= 1) or in cells.
  float = { width = 0.92, height = 0.92 },
}
```

## Health

`:checkhealth opentui` checks popup.nvim, plenary, bun, the binary (and whether it is stale), its version and that every module imports.

## Development

```bash
make build        # bin/opentui-nvim (needs bun)
make test         # lua specs, then bun test + tsc + biome in ts/ against the built binary
make integration  # the Lua launcher against the binary, throwaway XDG tree
make smoke        # tmux: :OpenTUI md in a real nvim
make check        # stylua --check
```

`scripts/tmux-capture.sh` runs any command in a private tmux, presses keys and prints the screen. `scripts/tui-test.mk` is the shared `tui-test` target for plugins.
