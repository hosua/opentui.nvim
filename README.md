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
| `:OpenTUI demo` | A list window declared from Lua: sections, rows, marks, search, two extra keys. Selections and actions come back through `vim.notify`. |
| `:OpenTUI demo popup` | The same spec through the `popup.list_menu` fallback. |
| `:OpenTUI demo app` | A `ui.app`: a TypeScript screen that calls a Lua handler, hears an event, retitles itself, resizes and logs. See "Apps" below. |
| `:OpenTUI log` | The tail of the log apps write to (`stdpath("state")/opentui.log`). `q` closes. |
| `:OpenTUI demo confirm`, `input`, `form` | The dialogs below, each reporting its answer through `vim.notify`. Add `popup` for the fallback. |
| `:OpenTUI theme dump` | Print the colour tokens windows are drawn with (JSON). |

### `:OpenTUI md`

Run `:OpenTUI md doc.md` and press Enter. The float holds the viewer. The bottom border shows the key legend.

![:OpenTUI md](docs/media/md.png)

![:OpenTUI md, end to end](docs/media/md.gif)

Search with `/`, then `n` and `N` for the next and previous match.

![Search in :OpenTUI md](docs/media/md-search.png)

## Declaring a window from Lua

The full API is documented one page per item in [docs/api](docs/api/index.json). Every example there has an output generated from the real code, and `make check` fails when one is stale.

`require("opentui.ui").list(spec)` opens a window of sections and rows. The plugin owns the data and the actions and never draws. The host in the binary draws it, and the float's title and key legend are Neovim's own border text.

![`:OpenTUI demo` in the dark theme](docs/media/demo.gif)

Dark theme: open, mark two rows, press `t`, search, fold a section, close.

![`:OpenTUI demo` in the light theme](docs/media/demo-light.gif)

Light theme: the same flow on the one_light palette.

- The window follows the active base46 theme.
- Every text colour keeps a contrast ratio of 4.5:1 or better against the window background. This includes the key legend and the selected row. See `ui.min_contrast`.

```lua
local h = require("opentui.ui").list({
  id = "my.menu",                          -- one window per id: opening it again refocuses
  title = "Pick a target",
  intro = { "Mark two rows to diff a range." },
  sections = {
    { id = "t", title = "Targets", rows = {
      { id = "wt", label = "working tree", hint = "3 files changed", data = { kind = "wt" } },
      { id = "m", label = "origin/main", hint = "2 ahead", hl = "warn" },
    } },
  },
  multi = true, search = true,
  keys = { { key = "t", desc = "tag", action = "tag" } },
  on_select = function(row, ctx) vim.print(row.data, ctx.marked) end,
  on_action = function(action, ctx) vim.print(action, ctx.row.id) end,
})
h:set_rows("t", more_rows)                 -- the cursor stays on its row id
```

Spec fields:

- `id` (required), `title`, `intro` (a list of lines, a foldable help section).
- `sections`: each `{ id, title, collapsed, rows }`. `rows` may be the string `"loading"` until a patch brings them.
- Row fields: `id` (required, unique), `label`, `hint`, `hl` (a token: `danger`, `warn`, `ok`, `info`, ...), `mode`, `lhs`, `marked`, `disabled`, `data`.
  - `data` stays in Lua and is returned untouched. Functions never cross to the host.
- `columns`: `"auto"` (two columns when the window is wide enough), `1` or `2`.
- `keys`: `{ key, desc, action, priority, danger }`. The legend is generated from the same table that binds the keys. A higher `priority` drops first when the window is narrow. `q close` never drops. A key on a standard navigation key is an error.
- `multi` (marks with `␣`), `search` (`/`, then `n` and `N`).
- `on_select(row, ctx)`, `on_action(action, ctx)`, `on_close(reason)`. `ctx` is `{ row, section, marked, query, handle }`.
- `width`, `height` (cells, or a share below 1; default fits the content), `renderer` (`"auto"`, `"opentui"` or `"popup"`).

The handle:

- `h:update(patch)` with `{ title, marks, sections = { [id] = { rows = ... } } }`, `h:set_rows(section_id, rows)`, `h:set_title(text)`, `h:mark(ids)`.
- `h:close(reason)`, `h:is_open()`, `h:focus()`.

A bad spec raises before anything opens, with the field path: `sections[2].rows[5].id: expected non-empty string, got nil`. A callback that throws is a notice, not a dead window.

Standard keys, always bound:

- `j` `k` and the arrows move. `J` `K`, `C-d` `C-u`, `PgDn` `PgUp` and `⇧↓` `⇧↑` jump between headers.
- `⏎` toggles a header or selects a row. `⇥` and `za` fold. `l` and `h` open and close. `zR` and `zM` open and close all.
- `gg`, `G`, `Home` and `End` go to the ends; a count picks row N (`3gg`, `2End`). `/` searches, `n` and `N` step through the matches, `Esc` clears them. `␣` marks. `q` closes.
- The mouse selects a row and folds a header; the wheel moves the cursor.

When the binary is missing and cannot be built, or `renderer = "popup"`, the same spec opens through `popup.list_menu`: the same sections, rows, order and plugin keys, without folding, marks, search or live layout. `:checkhealth opentui` says which renderer is active.

The window talks to Neovim over a live msgpack-RPC channel (the `$NVIM` socket). The messages are in `ts/src/lib/protocol.schema.json`; `ts/test/fixtures/protocol_messages.json` is validated against it from both Lua and TypeScript. Colours come from theme tokens resolved from highlight groups (`:OpenTUI theme dump`), with a contrast guard (`ui.min_contrast`).

Run the host without Neovim, for tests and for a quick look:

```sh
bin/opentui-nvim host --spec=spec.json --theme=tokens.json               # interactive, own border and legend
bin/opentui-nvim host --spec=spec.json --script=keys.json --frames=out/  # no terminal: one frame per "frame" step
```

### Dialogs: confirm, input, form

Three more specs, opened the same way and drawn by the same host. Each has a popup.nvim fallback.

```lua
local ui = require("opentui.ui")

ui.confirm({
  title = "Discard changes", danger = true,
  lines = { "lua/mappings.lua", "This cannot be undone." },
  choices = { { key = "y", label = "discard" }, { key = "n", label = "keep", default = true } },
  on_choice = function(key) end,           -- the key, or nil when cancelled
})
local key = ui.confirm.sync(spec)          -- blocks, returns the key (nil when cancelled); also from a mapping or :lua

ui.input({
  title = "New branch", prompt = "Branch name", default = "feature/",
  validate = function(text) if text:find("%s") then return "no spaces" end end,
  complete = function(text) return { "feature/a", "feature/b" } end,
  on_submit = function(text) end,          -- the text, or nil on Esc
})

ui.form({
  title = "Settings",
  fields = {
    { id = "auto", label = "Autosave", type = "toggle", value = true },
    { id = "mode", label = "Mode", type = "choice", choices = { "fast", "safe" }, value = "safe" },
    { id = "retries", label = "Retries", type = "number", value = 3, min = 0, max = 10 },
    { id = "name", label = "Name" },
  },
  on_change = function(id, value) end,
  on_submit = function(values) end,        -- { auto = true, mode = "safe", ... }
})

ui.toast({ "saved" }, { level = "ok" })    -- no process: popup.nvim's float.toast
ui.toast({ "formatting…" }, { close_on_activity = false, timeout_ms = 4000, on_close = function() end })
ui.notice({ "read this" }, { level = "warn", wait = true, on_close = function() end })
```

- `ui.confirm.sync` redraws the window and answers its keys while it waits, so it works from a mapping or `:lua` (where Neovim's own loop does not run until the call returns). `C-c` does nothing (as in every window); `q` and `Esc` cancel (nil). With **no UI attached** (headless, a script, CI) nobody can answer, so it does not wait and opens nothing: it returns the key of the choice marked `default` (nil when none is) and passes it to `on_choice`. Prefer `on_choice` when you can: a blocking call freezes everything else.
- `ui.toast{ close_on_activity = false }` is for a message that must outlive the cursor moves its own cause triggers: only the timeout closes it. It needs popup.nvim from `b28266f` (an older copy ignores it; `ui.features.toast_close_on_activity` says).
- `on_close(reason)` of a toast or notice runs once when the window is gone, however it went: after `⏎` or `Esc` with `wait = true`, on close or timeout otherwise. The reason is one of `"event"` (a `dismiss_on` event or predicate closed it), `"timeout"` (`timeout_ms` elapsed), `"quit"` (a key, the cursor moving, `h:close()`) and `"error"` (a `dismiss_on` function threw). `h:close(reason)` reports the reason you give.

#### A message that waits for an event

```lua
local n = ui.notice({ "caps lock is on" }, {
  level = "warn", position = "top_right",
  timeout_ms = false,                              -- stays until dismissed
  dismiss_on = { event = "User CapsLockOff" },     -- or { event = "CursorMoved", pattern = "…" }, a list of those,
  on_close = function(reason) end,                 -- or a function() -> boolean, polled every `poll_ms` (default 200)
})
n:close()                                          -- also closes it; reason "quit" (or the one you pass)
```

- A `dismiss_on` event that fires where Neovim forbids closing a window (`TextYankPost`) closes it as soon as the event is over; `on_close` waits until it is gone.
- `timeout_ms = false`, `dismiss_on`, `poll_ms`, `focusable` (default false: never takes the cursor) work on `ui.toast` and `ui.notice`. They stay Lua floats: no process, and no timer or autocommand survives the close. `ui.features.dismiss_on`.
- `focusable = true` takes the cursor and the `keys` table (below); `q` and `Esc` close it.

#### Levels

`level = "plain" | "info" | "warn" | "danger"` on `ui.notice`, `ui.toast` and `ui.confirm` (`"ok"` stays a level; `"error"` is an alias of `"danger"`; `danger = true` on a confirm is `level = "danger"`).

- `plain`: no glyph, default tokens. `info`: the `info` token. `warn`: the `warn` token and `icons.warn`. `danger`: the `danger` token and `icons.danger`.
- The glyphs are config (`setup({ icons = { warn = "⚠", danger = "✖" } })`): a user without a wide-glyph font changes them, `""` draws none. Colours are theme tokens, never hex. `ui.features.levels`.
- `ui.confirm.yn(message, on_choice, opts)` asks `[y/n]` (default No); `ui.confirm.ync` adds `c` for cancel. The choice is `"y"`, `"n"`, `"c"` or nil. A capital answers as its lowercase choice (caps lock: `Y` is `y`); that is `fold_case = true`, which any `ui.confirm` may set (a choice that is the capital itself keeps it). `opts` is any `ui.confirm` field except `choices`, `lines` and `on_choice`. `ui.features.confirm_yn`.

#### Keys on every modal

`keys = { { key, desc, action, priority, danger } }` is accepted by `notice` and `toast` (with `focusable = true`), `confirm`, `input`, `form`, `app`, `list`, `table`, `tree` and `tabs`. The legend is built from it; a press runs `on_action(action, ctx)` (a danger key asks first). In an `input` and a `form` only chords (`<C-x>`, `<A-x>`) are accepted, because a plain key is text. A confirm's choice keys and the window's own keys are refused with the field path. `ui.features.keys_all`.

`ui.tabs{ keys, on_action }` takes the table for the whole window: every tab's legend shows it, a tab's own key on the same key wins, and a key the tab's body owns (`s` in a table) is left out of that tab. A press runs the window's `on_action(action, ctx)` with `ctx.tab`; the tab's own `on_action` keeps its own actions, even of the same name. A form tab takes none.

**Fallbacks.** With `renderer = "popup"` a confirm's footer lists the choices, `j/k move`, `⏎ pick`, your keys and `q/Esc cancel`, written per `setup({ legend })` (bottom, top, none, separator, icons); its keys are bound. An input's chord keys are mapped in the command line while the prompt is open (not when another plugin replaces `vim.ui.input`). A form's keys join its list. Lists, forms and flattened table/tree/tab/preview menus use `popup.list_menu`'s bindings. Their borders follow the same legend and title settings; with `meaning_colors = false`, level labels use the ordinary label colour.

- `confirm`: a choice's key answers at once, `⏎` answers the selected one, `j` `k` move, `Esc` and `q` cancel. A danger dialog is titled in the danger colour and draws the choices that are not the default as danger. The default choice starts selected.
- `input`: `validate` puts its message under the field as you type and refuses `⏎` while it stands; `⇥` cycles the candidates of `complete`; `secret` masks the text with bullets.
- `form`: a toggle flips and a choice cycles on `⏎` or `␣`; text and number fields edit in place (`⏎` keeps, `Esc` drops); a number out of range stays in the field with the reason. `^S` submits.
- Fallbacks: `popup.confirm` for the confirm, `vim.ui.input` (`inputsecret` for a secret) for the input, a `popup.list_menu` of the fields for the form.

### Tables, trees, tabs and a preview pane

```lua
local ui = require("opentui.ui")

ui.table({                                  -- sort with `s`; the header shows ▴ or ▾
  id = "procs", title = "Processes",
  columns = { { id = "pid", title = "pid", align = "right" }, { id = "mem", title = "memory", align = "right" } },
  rows = { { id = "p1", cells = { pid = 4821, mem = "912 MB" }, sort = { mem = 912 } } },
  sort = { column = "mem", dir = "desc" }, multi = true, search = true,
  keys = { { key = "x", desc = "kill", action = "kill", danger = true } },
  on_select = function(row, ctx) end, on_action = function(action, ctx) end,
})

ui.tree({                                   -- l/h open and close, za folds, J/K jump between top-level nodes
  id = "files", title = "Files",
  rows = {
    { id = "src", label = "src", expanded = true, children = { { id = "src/a.lua", label = "a.lua", hint = "M" } } },
    { id = "vendor", label = "vendor", lazy = true },
  },
  on_expand = function(node, cb) cb(list_children(node.id)) end,   -- cb(nil, "message") shows the error under the node
  on_select = function(row) end,
})

ui.tabs({                                   -- 1-9, [ and ] switch; each tab keeps its cursor, folds, marks and sort
  id = "mgr", title = "Session manager",
  tabs = {
    { id = "s", title = "Sessions", spec = { sections = { ... } } },       -- a list
    { id = "p", title = "Processes", spec = { columns = { ... }, rows = { ... } } },   -- a table
    { id = "f", title = "Files", spec = { rows = { ... }, on_expand = fn } },          -- a tree
  },
  on_tab = function(id) end,
})

ui.list({                                   -- also `preview` on a table and a tree
  id = "pick", sections = { ... },
  preview = { position = "right", on_preview = function(row, cb)
    cb({ file = row.data.path })            -- or "text", { "lines" }, { lines, lang }, { diff = "unified text" }, cb(nil, "error")
  end },
})
ui.preview({ id = "p", rows = { ... }, position = "bottom", on_preview = fn })   -- a flat list whose pane is always there
```

- `table`: `columns` are `{ id, title, width, align, sort }`; a row is `{ id, cells = { [column id] = text }, sort = { [column id] = number }, hl, cell_hl, marked, disabled, data, children, expanded }`. `s` cycles the sort (each column ascending, then descending, then none), `S` reverses it (with no sort: the order you gave, backwards); `sort` gives a number to order "912 MB" by. Marks, search, keys and callbacks work as in a list.
  - `cell_hl = { [column id] = "warn" }` colours single cells by meaning (`danger`, `warn`, `ok`, `info`, or a text token); the rest of the row keeps `hl`; a disabled row stays dim.
  - `children` (rows, same shape) make a tree table: a row folds its children, siblings sort inside their parent so the tree order survives `s` and `S`, children are indented under a `▾`/`▸`. `Tab` and `za` fold, `l` and `h` open and close, `zR` and `zM` do all, a click on the chevron folds. `⏎` still selects. Ids are unique across levels. `expanded = true` starts a row open.
  - `intro = { "text", { segs = { { "1 zombie", "warn" } } } }` puts lines above the header (they give way when the window is short); `h:update { intro = {…} }` replaces them and `intro = false` removes them. `h:update { empty = "text" }` replaces the empty text of a table or tree (`false`: the default).
- `tree`: a node is `{ id, label, hint, hl, marked, disabled, data, children, lazy, expanded }`. `⏎` folds a branch and selects a leaf. A `lazy` node is filled by `on_expand(node, cb)`: the node shows a loading row until `cb(children)` (or `cb(nil, err)`, or 5 s) answers.
- `tabs`: each tab is `{ id, title, spec }`; the tab kind is `kind`, or `sections` (list), `columns` (table) or `rows` (tree). The legend is the active tab's plus `1-N tab` and `[/] prev/next tab`. A tab id cannot contain a dot.
- `preview`: the pane shows what `on_preview(row, cb)` gave for the row under the cursor, after a 120 ms pause. `cb` takes lines, `{ file = path }` (read and coloured by filetype, first 400 lines), `{ diff = text }` (green, red and blue by meaning) or `cb(nil, message)`. `p` shows or hides the pane and `<C-f>` `<C-b>` scroll it; a terminal too narrow for it draws the body alone. An answer for a row the cursor already left is dropped.
- Keys marked `danger = true` ask first: a danger `ui.confirm` names the row (default answer No) and the action runs only on `y`. `confirm = false` on the key skips the question. When rows are marked the question names every marked row and says how many; a body taller than the window scrolls with `j`/`k` (the legend then reads `j/k scroll`, and `y`/`n` still answer); `marks = false` on the key keeps the one-row question for a key that ignores marks.
- Marks: `h:marks()` returns the ids marked right now (a copy; the active tab's in tabs; `ctx.marked` carries the same list in every callback), and `on_marks = function(marked, ctx) end` runs when the user marks or unmarks a row (not for `h:mark`, which you called yourself). Both work on a list, table, tree and tab.
- `free_keys = { "p", "g" }` hands the core's own `p` (the pane toggle) and `g` (the `gg` prefix; `G` stays) to your keys: a plugin key on `p` or `g` is refused unless the spec frees it, and the legend stops listing the core's entry. `<C-f>`/`<C-b>` stay the pane's and are listed while the pane shows.
- `preview = { body_first = true }` makes the pane give way as soon as the body would lose width (no 56-cell cap), so a wide table keeps its columns; it is decided on the current size, so a resize brings the pane back. `cb` also takes `{ markdown = text }` (headings, bold, italic, `code`, links, lists, quotes and fenced code coloured by the theme) and `{ styled = { "plain line", { { "deleted ", "danger" }, { "cwd" } } } }` (each piece names a colour from the row colours).
- Digits are Vim counts (`3j`) in a list, table or tree: an accepted exception to "every key is in the legend" (07). In tabs they pick a tab instead. `zR` opens only what is loaded; it never fetches a lazy node.
- A window with a pane opens wide enough for the list and the pane (at least 72 cells for a pane on the right) and tall enough to read a diff; a window narrower than 28 cells says `window too small` with the size it needs.
- The diff colours are the tokens `add`, `remove`, `change` and `hunk`, read from `Added`, `Removed`, `Changed` and `DiffText` (then `DiffAdd`, `DiffDelete`, `DiffChange`, then the ok, danger, warn and info colours) and kept at 4.5:1. The window title is guarded the same way (`OpenTUITitle`).
- `ui.list` also takes `start` (a row id the cursor begins on). `search = true` on a list, table, tree or tab turns on `/`, `n`, `N` (digits and brackets are typed into the query, not read as tab keys).
- `esc = "close"` on a list, table or tree (or on the tabs window, for every tab) makes Esc close the window as `q` does, for a transient picker; the legend then shows `q/Esc close`. With a search active Esc clears it first. The default stays `q` only: Esc closes only transient dialogs.
- Tabs can change while open: `h:add_tab({ id, title, spec, index = n, select = true })` (at most 9) and `h:remove_tab(id)` (the last tab stays; the active tab goes to its right neighbour, else its left, without an `on_tab` call). `h:focus()` takes the window and terminal mode back even right after a notice or a confirm closed.
- Keys may be written `<A-x>` or `<M-x>` (Alt; `<A-X>` is Alt+Shift+x, `<A-CR>` and the like work, `<A-Esc>` does not). The legend reads `A-x`. A section takes `hide_count = true` to leave `(N)` out of its header.
- Handle: `h:busy(text)` shows a loading line above the bottom border until `h:idle()`; `h:select(id)` moves the cursor (the active tab's, in tabs); `h:select_tab(id)`; `h:set_rows(rows)` for a table or tree, `h:set_rows(tab_id, rows)` (or `h:set_rows(tab_id, section_id, rows)` for a list tab) for tabs; `h:update(patch)` takes `{ title, rows, sort, marks, cursor }`, and for tabs `{ title, active, tabs = { [id] = patch } }`.
- Popup fallback: a table is a list menu of aligned text (`s` sorts), a tree is its visible rows (`⏎` opens a branch), tabs show the active tab and switch with `1`-`9`, `[` and `]`. popup.nvim has no preview pane, so a window with one says so once.
- `:OpenTUI demo tabs|table|tree|preview [popup]` opens each.

### Apps: your own screen in TypeScript

When no spec fits, a plugin ships a `.tsx` file and opens it as a window. The app uses the same widgets, theme and legend as the spec windows. Lua keeps the data and the actions and exposes only the functions it names. The walkthrough is in [docs/first-window.md](docs/first-window.md).

```lua
local h = require("opentui.ui").app({
  id = "git-gud.diff",
  title = "Diff",
  entry = plugin_root .. "/opentui/diff.tsx",       -- a .ts or .tsx file
  args = { target = "HEAD", cwd = vim.fn.getcwd() }, -- one JSON object, not argv
  handlers = {                                       -- the only Lua functions the app can call
    open_file = function(p, ctx) vim.cmd.edit(p.path) return { ok = true } end,
  },
  on_close = function(reason) end,                   -- "quit", "replaced" or "error"
})
h:emit("files", { count = 3 })                       -- an event for the app
```

```tsx
import { AppWindow, useApp, useAppEvent, useAppKeys } from "opentui-nvim/app";

export default function main(args: { target: string }) {   // the args object from Lua
  const app = useApp();                                    // call, setTitle, resize, log, close, focused, busy, theme
  useAppEvent("files", (p) => { /* h:emit("files", p) */ });
  const legend = useAppKeys([{ key: "o", desc: "open", run: () => void app.call("open_file", { path: "a.lua" }) }]);
  return <AppWindow legend={legend}>{(inner) => <text>{args.target}</text>}</AppWindow>;
}
```

- The host is `opentui-nvim app <entry>`. The entry's default export (or `main`) is a function of the args object that returns the screen. It runs on the same widget library as `run` (no `node_modules`; `opentui-nvim/app`, `opentui-nvim/ui`, `@opentui/*`, `react`).
- `app.call(name, payload)` is a request: Lua answers with the handler's return value (JSON data) or an error that the promise rejects with. A name Lua did not declare is refused; a handler that throws is logged and returned as an error. The window stays open. Requests time out after 5 s.
- `h:emit(name, payload)` sends the app an event (`useAppEvent(name, fn)`). Events sent before the first frame wait and arrive in order. `h:busy(text)` and `h:idle()` show and clear the loading line above the border (`useApp().busy`; `AppWindow` draws it).
- `app.setTitle(text)` retitles the float; `h:set_title(text)` does the same from Lua. `app.resize(w, h)` asks for another inner size; Lua clamps it to the screen (at least 28x6, the smallest window AppWindow draws) and answers with what it granted. `app.log(level, message)` appends a line to the log file (`debug`, `info`, `warn`, `error`); `:OpenTUI log` shows it.
- `useApp().focused` is false while a dialog or another window has the keyboard (Neovim sends `focus`); `useAppKeys` keys are inert then. `app.close(reason)` ends the window.
- `useAppKeys(keys)` binds the key table and returns the legend that is published to the float footer, so keys and legend cannot drift. `q` closes and never drops; `{ esc: true }` makes it `q/Esc`.
- An app has no popup fallback. Without the binary (and without bun to build it) the window does not open, says why, and `on_close("error")` runs. Run it standalone with `opentui-nvim app app.tsx --args='{"target":"HEAD"}'`: it draws its own border and `call` rejects. `--script keys.json --frames dir` runs it without a terminal: `keys.json` is a JSON array of steps (`{"key":"j"}`, `{"keys":["j","j"]}`, `{"wait":"idle"}`, `{"resize":[60,20]}`, `{"click":[x,y]}`, `{"frame":"name"}`; key names `j`, `C-d`, `S-down`, `return`, `escape`, `tab`, `space`, `up`, `down`, `backspace` …) and each `frame` step writes `dir/name.txt`.
- The example is `ts/examples/hello-app/app.tsx`; `:OpenTUI demo app` opens it.

### A list that filters

`search = "filter"` makes `/` narrow the list as you type instead of jumping: only the rows that match stay (fuzzy, folded sections included, the intro hidden), sections and groups with no match go, a query line under the list shows `/query` and `N of M`, `↑ ↓` (or `C-n` `C-p`) move through the matches while typing, `⏎` keeps the filter, `Esc` at the prompt gives it up and `Esc` after keeping it clears it. There is no `n`/`N` in this mode; the legend says `/ filter`. `search = true` (or `"jump"`) is the old behaviour. The popup fallback has no search either way.

### A list laid out like a keymap table

A list can hold titled groups inside a section, a subtitle, a styled and wrapping intro, shared key columns and a window sized to its content. This is the layout keymap-helper draws, and the frame is the same text as its old renderer's at 100, 140 and 200 columns (the golden files are in `ts/test/fixtures/keymap_frames`).

```lua
ui.list({
  id = "kh.list", title = "Keymaps", search = true,
  section_style = "inline",                 -- `▾ Title (N)  ·  subtitle`, blank lines between blocks
  row_columns = { mode = 5, lhs_max = 22 }, -- mode letters padded; one key column for every open section
  label_min = 24, max_width = 96,           -- a label keeps 24 cells before two columns give way to one
  columns = "auto",
  intro_title = "How to read this list", intro_collapsed = false,
  intro = {                                  -- plain lines, or styled segments that wrap at their separators
    { segs = { { "Modes   ", "section" }, { "n", "mode" }, { "ormal", "desc" }, { " · ", "desc", true }, { "i", "mode" }, { "nsert", "desc" } }, hang = 8 },
  },
  select_desc = "jump",                      -- the word for ⏎ in the legend
  sections = { { id = "custom", title = "Custom", subtitle = "lua/mappings.lua", groups = {
    { id = "g1", title = "General", rows = { { id = "r1", mode = "n", lhs = ";", label = "enter command mode" } } },
  } } },
})
```

- `section.groups = { { id, title, rows } }` replaces `rows`. A group title is a cursor stop and a `J`/`K` stop; `⏎` on it folds the section, and selecting it lights the group quietly (only as far as every text colour still reads). The count in the header is rows only. `h:set_rows(section, groups)` replaces the groups of a grouped section.
- `section_style = "inline"`, `section.subtitle`: the header reads `▾ Title (N)  ·  subtitle`, indented two cells; each group after the first moves between the two columns as one block. Cells are clipped one cell short of the border.
- `intro` lines are strings or `{ segs = { { text, token, sep? } }, hang }`. Segments marked `sep` are the only break points; a wrapped line drops the separator and hangs `hang` cells. `intro_title`, `intro_collapsed`.
- `row_columns`: the mode letters are padded to `mode` cells and the key column is as wide as the longest key among the open sections, capped at `lhs_max` (longer keys end in `…`).
- `label_min`: `columns = "auto"` keeps two columns only while each holds the fixed part of a row plus this much label. `max_width`: the widest one column grows when the window is sized to its content (never narrower than the legend).
- Closing: `h:close()` hides the float and returns the cursor to the window the list was opened from at once, so `ctx.handle:close("select")` can be followed by opening a file.

Smaller additions in this wave:

- `select_desc` on a list, table or tree names what `⏎` does (`load`). With no `on_select` the legend leaves `⏎` out. A search jump (`⏎` at the prompt, `n`, `N`) also finds rows in folded sections and opens the one it lands in.
- A table column with `fill = true` takes the width the other columns leave.
- A preview pane is titled with the row's label (never its id) and gives way when the list would shrink below what its rows want (up to 56 cells): the pane is dropped and `p` leaves the legend.
- A tab whose spec has `fields` is a form: `{ id = "settings", title = "Settings", spec = { fields = { ... }, on_change = function(id, value, ctx) end, on_submit = function(values, ctx) end } }`. `h:update{ tabs = { settings = { values = { auto = true } } } }` sets values.
- `ui.toast(lines, { position = "top_right" })`; toasts in a corner stack instead of overlapping.
- Choice keys in `ui.confirm` are shown as written (`Y`, `N`).
- `ui.app { position = "right", size = 0.4, modal = false, focus_key = "<C-w>m" }` puts the app against an edge of the editor and opens it without the cursor: the editor stays usable, the app ignores keys until it is focused (`h:focus()`, `:OpenTUI focus [id]`, `focus_key`, or `<C-w>w`) and `h:blur()` hands the cursor back. `require("opentui").ensure(cb)` calls `cb(ok, why)`. `opentui-nvim app --script` takes `{"emit": name, "payload": …}` steps. See the API pages for each.
- `ui.app`: `h:set_title("Delete 3 files?", { danger = true })` (or `app.setTitle(text, { danger: true })` in the app) draws the title in the danger colour until the next plain `set_title`. The contrast guard keeps that title red (it moves the lightness, not toward the text colour), and `dim` and disabled rows reach 4.5:1.

### Stacked windows: `parent`

Every window is one `opentui-nvim` process, about 90-110 MB of RSS (a shared ~55 MB mapping of the binary plus 30-50 MB of its own). A palette, a menu or a confirm opened over a big screen used to start a second one.

- `parent = handle` (or `parent = true` for the OpenTUI window that has the cursor) in any `ui.list`, `table`, `tree`, `tabs`, `preview`, `confirm`, `input` or `form` spec draws the window inside the parent's process: its own session on the same socket, no float and no job.
- It is drawn over the parent with its own border, title and legend, centred and never bigger than the parent. It has the keys while it is open, and the parent has them again when it ends.
- Closing the parent closes the stacked windows at once; their `on_close` hears `"parent"`.
- A window that cannot be stacked (no parent, the parent is mounting or closing, the parent is a `ui.app`, an older binary, `modal = false`, a `position`) opens on its own as before. No error.
- It is opt-in because only the plugin knows whether a window is a sub-window of its screen: open it first and close the parent after only when it should go with the parent.
- `ui.features.child_windows` is true when this copy knows `parent`. See [stacked windows](docs/api/stacked-windows.md).

### Feature detection

`require("opentui.ui").features` is a read-only table of booleans for every optional field and window: `features.esc`, `.start`, `.search`, `.multi`, `.preview_pane`, `.groups`, `.form_tab`, `.select_desc`, `.app_danger_title`, `.toast_top_right`, `.app`, `.app_emit`, `.confirm_sync`, `.toast_close_on_activity`, `.search_filter`, `.table_search_filter`, `.range_marks`, `.key_marks`, `.table_tree`, `.table_cell_hl`, `.on_marks`, `.marks_read`, `.tabs_dynamic`, `.keys_alt`, `.free_keys`, `.preview_body_first`, `.preview_markdown`, `.app_mdview`, `.app_mdreader`, `.app_full`, `.key_when` (false: named in the design, not built) and so on. `require("opentui.features").list()` returns all of them. An unknown name is `false`. A plugin reads these instead of setting a field and catching `unknown field`.

```lua
local ui = require("opentui.ui")
if ui.features.esc then spec.esc = "close" end
```

## CLI reference

```text
opentui-nvim run <entry> [-- args...]    load a plugin app (.ts/.tsx) at runtime
opentui-nvim app <entry> [--args=json]   run a plugin app as a Neovim window (ui.app) or standalone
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
- Keys: `j k` move, `gg G Home End` first and last, `^d ^u PgUp PgDn` half page, `^f ^b` page, `/` search, `n N` next and previous match, `q` or `Esc` quit. Counts work (`5j`, `12G`, `3Home`).
- Nothing else is bound. No arrow keys. The border legend lists exactly these keys, and a test fails if they drift.

![md view in a terminal](docs/media/md-view.png)

## Lua API

```lua
local opentui = require "opentui"

opentui.bin()                          -- path of the binary
opentui.ensure(function(ok) end)       -- build if missing or stale, then call back
opentui.argv("md view", { file = f })  -- { "md", "view", "--file=<f>" }
local md, err = opentui.run(opentui.argv("html2md", { file = "page.html", main = true }))
-- opentui.open(args, opts) is deprecated: use require("opentui.ui").app
```

| Function | What it does |
|---|---|
| `setup(opts)` | Optional. See Configuration. |
| `argv(subcmd, flags)` | Pure. Builds the argument list. A string or number flag becomes `--name=value`. `true` becomes `--name`. `false` and `nil` are dropped. A list repeats the flag. `flags._` are positionals after the subcommand. `flags["--"]` is passed to the app after `--`. |
| `run(args, opts)` | Non-UI commands. Blocks and returns `stdout, nil` or `nil, err`. `opts.stdin` and `opts.timeout` (ms, default 30000) are optional. With `opts.on_done(stdout, err)` it returns at once. |
| `open(args, opts)` | **Deprecated, use `ui.app`.** Warns once per session. UI commands in a floating terminal. Builds first if needed. Options: `title`, `legend` (a list of `{ "key", "desc" }` pairs for the border), `env`, `width`, `height`, `on_exit(code)`. `md` gets its legend in the border and runs with `--no-legend`. |
| `ensure(cb)`, `bin()` | See above. |

The float follows the window template:

- The title is centered in the top border.
- A one-line key legend sits in the bottom border and is never clipped.
- Colors are theme-linked groups only.

### Legend that follows the app's mode

**Deprecated, use `ui.app`** (an app publishes its legend over RPC). An app's keys can change per mode. `open()` sets `$OPENTUI_NVIM_LEGEND` to a temp file. The app appends one JSON line per change:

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
  -- After the last window closed: collect Lua garbage and give Neovim's freed C heap back to the OS
  -- (glibc `malloc_trim`, Linux only, 300 ms later). false leaves the memory to the allocator.
  trim_heap = true,
  -- Size of the floating terminal, as a share of the editor (<= 1) or in cells.
  float = { width = 0.92, height = 0.92 },
  -- Windows declared from Lua (opentui.ui).
  ui = {
    -- Smallest contrast ratio of text, key and description colours against the window
    -- background; below it they are blended toward the text colour. 0 turns the guard off.
    min_contrast = 4.5,
  },
  -- Takeover of Neovim's messages and command line (design/docs/11-messages.md). Off until turned on.
  messages = {
    enabled = false,
    -- false keeps the user's 'cmdheight'; true lets Neovim set it to 0 while attached.
    set_cmdheight = false,
    -- Milliseconds a one-line message and a warn toast stay. 0 keeps a one-line message until cleared.
    timeout_ms = 4000,
  },
  -- How every legend is drawn, by the Lua floats and (through `mount`) the TUI. House style as defaults.
  -- Key and description colours stay the groups PopupKey and PopupFooter: relink them to restyle.
  legend = {
    position = "bottom", -- "bottom" | "top" (in the title's border row) | "none"
    separator = "  ",
    icons = true,        -- ⏎ ␣ ⇥ ⌫ instead of Enter Space Tab BS
  },
  -- The eight toggles: the house style is the default of each, and each can be turned off.
  rules = {
    legend_position = "bottom", -- "bottom" | "top" | "none" (the one that is a value)
    icons = true,               -- key icons (⏎ ␣) instead of names (Enter Space)
    contrast_guard = true,      -- the 4.5:1 guard on muted text; false = the theme's own colours
    danger_confirm = true,      -- a `danger` key asks first
    centered_title = true,      -- false: the title sits at the left of the top border
    meaning_colors = true,      -- levels and `hl` tokens colour the text; false: the text colour
    error_modal = true,         -- an error is a modal that waits for a key (needs messages.enabled)
    dialog_takeover = true,     -- built-in prompts as a dialog (needs messages.enabled)
  },
  -- Glyph in front of a level's title (ui.notice, ui.toast, ui.confirm). "" draws none.
  icons = { warn = "⚠", danger = "✖", info = "", ok = "" },
}
```

`setup()` is optional. Unknown top-level keys produce a warning; an unknown key in `legend`, `rules` or `icons` and a wrong type raise with the field path (`legend.position: expected "bottom", "top" or "none"`, `rules.icons: expected boolean, got string`).

### The eight toggles and `:OpenTUI settings`

The house style is the default of each toggle, not a rule: any of them can be switched off, and a plugin that only calls `ui.list` loads nothing of the rest.

- `:OpenTUI settings` opens a `ui.form` with the eight. A change applies at once (the theme is resolved again, open windows hear a theme change, the message takeover attaches or detaches) and is saved to `stdpath("state") .. "/opentui/settings.json"` by writing a temporary file and renaming it. Only overrides are saved. Returning a rule to the value it would have without the file removes that override; removing the last override deletes the file. If saving fails, the choice still applies in memory and you get one warning until a save succeeds.
- A saved value overrides `setup()`. `:OpenTUI settings reset` deletes the file. A file that is not valid JSON is ignored with a warning; one field with a wrong type or an unknown name is dropped with a warning and the rest is kept.
- `legend_position` and `icons` also exist as `legend.position` and `legend.icons`. Order of precedence: the saved file, then `setup({ legend })`, then `setup({ rules })`, then the house style.
- `contrast_guard = false` means the theme's own colours: muted text may read below 4.5:1 (`:checkhealth opentui` says the guard is off).
- `meaning_colors = false` draws `danger`, `warn`, `ok` and `info` (titles, glyphs, `hl`, key colours) in the text colour in both renderers.
- `danger_confirm = false` runs a `danger` key at once. A `ui.confirm` you open yourself still asks.
- `error_modal = false` draws an error as a toast in the danger colours that goes by on its own. `dialog_takeover = false` draws a built-in prompt as plain lines at the bottom, not a dialog. They only matter when `messages.enabled` is true (it is off by default); with both off `vim.ui_attach` is never called.
- `centered_title = false` is `title_pos = "left"` in the Lua floats; the TUI's own border does the same through `mount`.

## Messages and the command line

Off by default. `require("opentui").setup { messages = { enabled = true } }` or `:OpenTUI messages on|off|status` takes over Neovim's messages (`vim.ui_attach` with `ext_messages`) and draws them with popup.nvim floats. Neovim 0.12.6 is the tested version; `:checkhealth opentui` warns on any other.

- Errors (`emsg`, `echoerr`, `lua_error`, `rpc_error`, `vim.notify` ERROR) open a modal anchored to the bottom. Any key closes it and is still acted on; `⏎` and `␣` only close it.
- Warnings become a toast. Ordinary messages use one line at the bottom. Several lines, long text and listings use a bordered float; text that does not fit goes to a scrolling pager (`j/k`, `<C-d>/<C-u>`, `gg/G`, `/` to search, `q`/`Esc` to close).
- `:messages` opens a `ui.list` with search.
- The command line (`:`, `/`, `?`), the mode, `showcmd` and the ruler are drawn too, because `ext_messages` takes them with it.
- Built-in prompts (`:confirm`, `:s///c`, `input()`, `inputlist()`) are shown in a float that never takes focus. Neovim still reads the answer keys.
- Safety: the callback and every draw run under `pcall`. The first error detaches, the built-in messages return and the lost message is echoed again. It never attaches headless, inside VS Code, or beside Neovim's built-in `ui2` or noice.nvim.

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
| `legend` | `LegendItem`, `NAV`, `PICKER`, `INPUT`, `YES_NO`, `OPTIONS`, `ANY_KEY`, `cellWidth`, `grid`, `publishLegend`, `footerKey`, `footerItems`, `footerWidth`, `footerFit(items, cols, dropOrder?)` (the float footer's key legend, trimmed to the width), `legendDropOrder(items)` (which keys go first when it is too narrow). |
| `rows` | `Seg`, `Row`, `clip`, `fit`, `pad`, `width`, `rowText`, `paneHeader`, `legendRows`. |
| `layout` | `Size`, `clamp`, `scrollTop`, `tooSmall`, and the two-column math: `ncols`, `balance`, `GUTTER`, `MIN_DESC`. |
| `theme` | `useTheme`, `ThemeProvider`, `makeTheme`, `loadThemeFile`, `themeFromMessage`, `DEFAULT_TOKENS`, `tokenColor`. Tokens come from Neovim; outside it the built-in dark palette. |
| `rpc`, `protocol` | `openRpc`, `connectRpc`, `noRpc`, the `Rpc` interface; the message types, `PROTOCOL`, `envelope`. |
| `app` | For `ui.app` apps: `useApp`, `useAppEvent`, `useAppKeys`, `AppWindow`, `AppProvider`, `makeBus`, the `AppMain` and `AppKey` types. |
| `fuzzy`, `history` | `score`, `rank`; generic undo and redo (`start`, `commit`, `undo`, `redo`). |
| `ui` | `Line`, `Rows`, `PaneHeader`, `Legend`, `Popup`, `TooSmall`, `useListNav`, `usePublishLegend`, and the widgets `Window` and `SectionList`. |
| `mdreader` | `MdReader`: a markdown page to read, with a cursor, vim motions, a search of its own, links and a jump list ([docs](docs/api/lib.MdReader.md)). |
| `mdview`, `md_links` | `MdView`, `syntaxStyle`, `mdLegend`, `extractLinks`, `stepLink`: the markdown viewer as an app component (below). |
| `tree` | `Tree`, a tree window body as an app component; `Widget` (any body: list, table, tree) and `SectionList` come from the main module. |

### A page viewer in an app: `MdView`

```tsx
<AppWindow legend={legend}>
  {(inner) => (
    <MdView
      content={page} title={name} legend={false} truecolor header={false} size={inner}
      onQuit={() => app.close("quit")} onLegend={setLegend}      // the legend the window publishes
      onLink={(link, view) => open(link.href, view.scrollTop())} // Tab / S-Tab pick a link (the page scrolls to it, the status line shows its target), ⏎ calls this
      keys={[{ key: "s", desc: "source", run: (view) => … }]}    // bound and listed from one table; a plugin key wins over the viewer's own
      history={{ canBack, canForward, onBack, onForward }}       // H and L, listed only while they can go
      initialScroll={saved}                                      // a history entry's position
    />
  )}
</AppWindow>
```

Inside an app it draws with the theme's tokens (`themed`, on by default there); `md view` keeps its own palette. `view` (second argument of every hook) has `scrollTop()`, `scrollTo(row)`, `headings()`, `scrollToHeading(n | text)`, `links`, `link()` and `quit()`. More props: `active={false}` binds no keys and lists none; `renderBlock={(block, ctx) => …}` draws a block yourself (`ctx.syntaxStyle` is the viewer's, so a code block keeps its colours; keep the function in `useCallback`); `viewRef` is filled with `view` so code outside a key callback can read `headings()` and scroll. A committed search colours its matches in the `match` token. A new `content` starts a fresh page: no link chosen, search cleared. `Tree` and `SectionList` take the same spec as the windows, a size, `onEffect` (an event for Lua, or `{ type: "quit" }`) and `onLegend`; `ts/test/app_components.test.tsx` mounts all three in an `AppWindow`.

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
- The binary is about 150 MB. The OpenTUI native library, tree-sitter assets and `three` are inside it. The default build leaves out Solid, `three`, WebGPU, QR codes and SSH (115 MB, and each window process uses about 9 MB less); a plugin app that imports one of them needs `make build-full`.
- Each window is one process of about 96 MB resident, 30 MB of it private; the rest is the executable's own pages, shared between windows. See [docs/memory.md](docs/memory.md).
- Only glibc is tested. Build with `OPENTUI_NVIM_LIBC=musl` for musl; that path is not tested.
- `md view` search scrolls to the matching block and colours the match in paragraphs, headings and table cells. A match inside a code block is found but not coloured, and one that crosses a bold or a link in the middle of a word is not coloured either.
- A same-host redirect to a soft-404 page looks like a real page.

## Development

```bash
make build        # bin/opentui-nvim (needs bun); build-full and build-debug are variants
make test         # lua specs, then bun test + tsc + biome in ts/ against the built binary
make integration  # the Lua launcher against the binary, throwaway XDG tree
make smoke        # tmux: :OpenTUI md in a real nvim
make check        # the API docs are current (make docs-check), then stylua --check
make docs         # run every example in docs/api and rewrite its output block and index.json
```

- `scripts/tmux-capture.sh` runs a command in a private tmux, presses keys and prints the screen.
- `scripts/tui-test.mk` is the shared `tui-test` target for plugins.
- Design decisions are in `DECISIONS.md`.
- Media is recorded by `docs/tapes/capture.sh`. The captures are listed in `docs/media/CAPTURES.md`.
