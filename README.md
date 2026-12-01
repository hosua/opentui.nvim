# opentui.nvim

The one shared [OpenTUI](https://opentui.com) base for every OpenTUI-based Neovim plugin. A plugin does not bundle its own copy of the framework. It ships a small app file. This plugin supplies the runtime, the colors, the key handling and the windows.

- **`bin/opentui-nvim`**: a Bun-compiled binary. It embeds every OpenTUI package (core, react, solid, keymap, qrcode, ssh, three, tree-sitter) and `mdream`. It loads each plugin's TUI with `run`.
- **`opentui-nvim` (TypeScript library)**: shared colors, palette, vim-like navigation, key legend, settings and UI components. Plugin apps import it.
- **`require("opentui")` (Lua)**: builds the binary, runs it, and opens its UIs in a `popup.nvim` float.

Users today: `keymap-helper.nvim` and `shellcheck-md.nvim`.

## Install

This is a private repo. lazy.nvim loads the local checkout. It clones from GitHub (which needs `gh auth setup-git`) only when the checkout is missing.

- Neovim 0.11 or later.
- [bun](https://bun.sh), to build the binary.
- `popup.nvim` at commit `e078ff7` or later. Older copies lack `popup.legend.footer`. `:checkhealth opentui` and `:OpenTUI md` say so instead of crashing.

```lua
-- lua/plugins/opentui.lua
return {
  {
    "hosua/opentui.nvim",
    dev = true,
    cmd = { "OpenTUI" },
    build = "make build",
    dependencies = {
      { "hosua/popup.nvim", dev = true, lazy = true },
      "nvim-lua/plenary.nvim",
    },
    opts = {},
  },
}
```

- `dev = true` makes lazy.nvim use the checkout. The `dev` path rules are in `lua/configs/lazy.lua`.
- `build = "make build"` builds the binary on install and update.
- If the binary is missing or older than `ts/`, the first `open()` rebuilds it and says why.

## Usage

| Command | What it does |
|---|---|
| `:OpenTUI build` | Build `bin/opentui-nvim` now. |
| `:OpenTUI modules` | Import every bundled package and report ok or fail. |
| `:OpenTUI md {file}` | View a markdown file in a float. |

### `:OpenTUI md`

Run `:OpenTUI md doc.md` and press Enter. The float holds the viewer. The bottom border shows the key legend.

![:OpenTUI md](docs/media/md.png)

![:OpenTUI md, end to end](docs/media/md.gif)

Search with `/`, then `n` and `N` for the next and previous match.

![Search in :OpenTUI md](docs/media/md-search.png)

## CLI reference

```text
opentui-nvim run <entry> [-- args...]    load a plugin app (.ts/.tsx) at runtime
opentui-nvim html2md [--url|--file|-]    HTML to markdown (mdream)
opentui-nvim md view [--file|--url|-]    vim-like markdown viewer
opentui-nvim modules [--json]            import every bundled package, print ok/fail
opentui-nvim version                     print the version
```

- Exit codes: `0` ok, `1` runtime failure, `2` bad usage.
- `--help` works on every command and subcommand.

### html2md

- `--url URL`, `--file FILE` or `-` (stdin, the default).
- `--select SEL` (repeatable), `--main`, `--clean`, `--origin URL`.
- `--redirects MODE`, for `--url` only:
  - `same-origin` (default): follow redirects on the same host only, for example `http` to `https`.
  - `any`: follow all redirects.
  - `none`: follow no redirects.
- A failed fetch prints `opentui-nvim: could not fetch <url>: <reason>` and exits `1`. This covers a non-2xx status, a network error, and a redirect to another host.

### md view

- Input: `--file FILE`, `--url URL` or `-`.
- Options: `--title T`, `--cache DIR`, `--refresh`, `--no-legend`, `--truecolor` / `--no-truecolor`. `--redirects`, `--select` and `--main` work as above.
- Keys: `j k` move, `gg G` first and last, `^d ^u` half page, `^f ^b` page, `/` search, `n N` next and previous match, `q` or `Esc` quit. Counts work (`5j`, `12G`).
- Nothing else is bound. No arrows, PageUp, PageDown, Home or End. The border legend lists exactly these keys, and a test fails if they drift.

![md view in a terminal](docs/media/md-view.png)

## Lua API

```lua
local opentui = require "opentui"

opentui.bin()                          -- path of the binary
opentui.ensure(function(ok) end)       -- build if missing or stale, then call back
opentui.argv("md view", { file = f })  -- { "md", "view", "--file=<f>" }
local md, err = opentui.run(opentui.argv("html2md", { file = "page.html", main = true }))
opentui.open(opentui.argv("md view", { file = f, title = "Notes" }), {
  title = "Notes",
  on_exit = function(code) end,
})
```

| Function | What it does |
|---|---|
| `setup(opts)` | Optional. See Configuration. |
| `argv(subcmd, flags)` | Pure. Builds the argument list. A string or number flag becomes `--name=value`. `true` becomes `--name`. `false` and `nil` are dropped. A list repeats the flag. `flags._` are positionals after the subcommand. `flags["--"]` is passed to the app after `--`. |
| `run(args, opts)` | Non-UI commands. Blocks and returns `stdout, nil` or `nil, err`. `opts.stdin` and `opts.timeout` (ms, default 30000) are optional. With `opts.on_done(stdout, err)` it returns at once. |
| `open(args, opts)` | UI commands in a floating terminal. Builds first if needed. Options: `title`, `legend` (a list of `{ "key", "desc" }` pairs for the border), `env`, `width`, `height`, `on_exit(code)`. `md` gets its legend in the border and runs with `--no-legend`. |
| `ensure(cb)`, `bin()` | See above. |

The float follows the window template:

- The title is centered in the top border.
- A one-line key legend sits in the bottom border and is never clipped.
- Colors are theme-linked groups only.

### Legend that follows the app's mode

An app's keys can change per mode. `open()` sets `$OPENTUI_NVIM_LEGEND` to a temp file. The app appends one JSON line per change:

- a list of `[key, desc]` pairs, or
- `{ "legend": [[key, desc], ...] }`.

The float's footer follows within about 150 ms. The window widens to fit it. The last valid line wins.

```tsx
import { publishLegend, usePublishLegend } from "opentui-nvim";
publishLegend([["j/k", "move"], ["esc", "back"]]);   // any time
usePublishLegend(modeLegend);                          // or a hook that re-publishes on change
```

Outside an nvim float these calls do nothing. An app that publishes needs no legend of its own inside the window.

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

`setup()` is optional. Unknown keys produce a warning.

## Writing a plugin app for `run`

- The entry is an ordinary `.tsx` file. Its top level starts the app. `process.argv.slice(2)` is the list after `--`.
- An entry may instead `export function main(args)`. A returned number is the exit code.
- No `node_modules` is needed. These specifiers come from the binary:
  - `@opentui/core`, `@opentui/react`, `react` and `@opentui/keymap` (with its subpaths), `@opentui/qrcode`, `@opentui/ssh`, `@opentui/three`, `three`, `mdream`, `solid-js`.
  - `opentui-nvim` and one subpath per module, such as `opentui-nvim/ui`.

```tsx
import { createCliRenderer } from "@opentui/core";
import { createRoot } from "@opentui/react";
import { NAV, useListNav, Legend } from "opentui-nvim";

function App() { /* ... */ }
createRoot(await createCliRenderer({ exitOnCtrlC: false })).render(<App />);
```

## Shared library (`opentui-nvim`)

Each module is also a subpath, for example `opentui-nvim/ui`.

| Module | Exports |
|---|---|
| `colors` | One named variable per hex (`slate900`, `blue400`, ...). The only place hex literals live. |
| `palette` | `C`, `CATEGORY_COLORS`, `modeColor`, `levelColor`, built from `colors`. |
| `truecolor` | `detectTruecolor`, `resolveTruecolor`, `settingsPath`, `nearest256`, `paint`. |
| `settings` | `loadSettings(app, schema)`, `saveSettings(app, obj)`: validated JSON in the nvim state dir. |
| `options` | `OptionRow`, `TRUECOLOR_ROW`, `cycle`. |
| `keys` | `keyName(event)`: an OpenTUI key event to `j`, `C-d`, `return`, `S-tab`. |
| `nav` | `initNav`, `navKey`: the vim list state machine (`j k gg G`, counts, `^d ^u ^f ^b`, `/ n N`). |
| `legend` | `LegendItem`, `NAV`, `PICKER`, `INPUT`, `YES_NO`, `OPTIONS`, `ANY_KEY`, `cellWidth`, `grid`, `publishLegend`, `footerKey`, `footerItems`, `footerWidth`, `footerFit(items, cols, dropOrder?)` (the float footer's key legend, trimmed to the width). |
| `rows` | `Seg`, `Row`, `clip`, `fit`, `pad`, `width`, `rowText`, `paneHeader`, `legendRows`. |
| `layout` | `Size`, `clamp`, `scrollTop`, `tooSmall`. |
| `fuzzy`, `history` | `score`, `rank`; generic undo and redo (`start`, `commit`, `undo`, `redo`). |
| `ui` | `Line`, `Rows`, `PaneHeader`, `Legend`, `Popup`, `TooSmall`, `useListNav`, `usePublishLegend`. |

## Developing a plugin

The runtime comes from the binary. Typecheck and unit tests run against the library source in this checkout. A plugin installs nothing: no `package.json` dependencies, no `bun.lock`, no `bunfig.toml`, no preload.

- The plugin's TypeScript directory (for example `tui/`) holds two git-ignored symlinks into this checkout:
  - `.opentui` points to `<opentui.nvim>/ts`.
  - `node_modules` points to `<opentui.nvim>/ts/node_modules`.
- React and `@opentui/*` then resolve to the same real path for the plugin's tests and for the library, so there is one copy. Hooks such as `usePublishLegend` and `useListNav` work under the plugin's own `bun test`.

1. Write `tsconfig.json`:

   ```json
   { "extends": "./.opentui/tsconfig.plugin.json", "include": ["src", "test"] }
   ```

   It maps `opentui-nvim` and every `opentui-nvim/<module>` to `ts/src/lib`.
2. Add the shared fragment to the plugin's `Makefile`:

   ```make
   OPENTUI_DIR ?= $(HOME)/dev/hosua/nvim/submodules/opentui.nvim
   TUI_DIR := tui
   include $(OPENTUI_DIR)/scripts/tui-test.mk
   test: tui-test
   ```

   - `tui-link` creates both symlinks. It runs `bun install --frozen-lockfile` in `<opentui.nvim>/ts` only when that `node_modules` is missing.
   - `tui-test` runs `bun test`, `tsc --noEmit` and `biome check .` in `$(TUI_DIR)`.
   - Without bun it says why it skipped and passes.
3. Git-ignore both links: `tui/node_modules` and `tui/.opentui` (no trailing slash on a symlink).
4. Render with `@opentui/react/test-utils` (`testRender`) inside `act`. See `ts/test/fixtures/plugin/widget.plugin-test.tsx`.

`test/plugin_react.test.ts` builds a throwaway plugin with only these two links, and shows the component test passes with them and fails without the `node_modules` link.

## Health

`:checkhealth opentui` checks:

- popup.nvim (with `legend.footer`) and plenary.nvim,
- bun,
- the binary, and whether it is older than its sources,
- the `version` output,
- that every bundled module imports.

## Limits

- Solid apps must be precompiled. The React installer is the only one, so the Solid JSX transform is not installed.
- The binary is about 135 MB. The OpenTUI native library, tree-sitter assets and `three` are inside it.
- Only glibc is tested. Build with `OPENTUI_NVIM_LIBC=musl` for musl; that path is not tested.
- `md view` search scrolls to the matching block. It does not highlight the match inside the block.
- A same-host redirect to a soft-404 page looks like a real page.

## Development

```bash
make build        # bin/opentui-nvim (needs bun)
make test         # lua specs, then bun test + tsc + biome in ts/ against the built binary
make integration  # the Lua launcher against the binary, throwaway XDG tree
make smoke        # tmux: :OpenTUI md in a real nvim
make check        # stylua --check
```

- `scripts/tmux-capture.sh` runs a command in a private tmux, presses keys and prints the screen.
- `scripts/tui-test.mk` is the shared `tui-test` target for plugins.
- Design decisions are in `DECISIONS.md`.
- Media is recorded by `docs/tapes/capture.sh`. The captures are listed in `docs/media/CAPTURES.md`.
