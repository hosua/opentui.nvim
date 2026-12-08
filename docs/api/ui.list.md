# ui.list
<!-- type: function -->
`ui.list(spec)` opens a window of sections and rows and returns a [handle](handle.update.md). Lua owns the data and the actions; the host draws.

## Fields

- `id` (required): one window per id. Opening the same spec again refocuses it; a different spec replaces it.
- `title`, `intro`: the title in the top border; `intro` is a list of lines, a foldable help section.
- `sections`: each `{ id, title, subtitle, collapsed, rows | groups, hide_count }`. `rows` may be the string `"loading"` until a patch brings them.
- Row fields: `id` (required, unique), `label`, `hint`, `hl`, `mode`, `lhs`, `marked`, `disabled`, `data`.
  - `hl` is a theme token: `danger`, `warn`, `ok`, `info`, `dim`, and the text tokens.
  - `data` stays in Lua and comes back untouched. Functions never cross to the host.
- `keys`: `{ key, desc, action, priority, danger, confirm, marks }`. The legend is built from this table. See [keys table](keys.md).
- `multi`: marks with `␣`. With `ui.features.range_marks`, `V` starts a visual range at the cursor row (the rows from there to the cursor show `○`), moving extends it, `␣` or `V` marks the whole range (or unmarks it when all were marked) and `Esc` cancels it. The legend lists `V range`, then `␣/V mark range` and `esc cancel range` while a range is open. A key of your own on `V` wins. A filter that leaves no rows shows `No matches` (`ui.features.filter_no_matches`). `search`: `true` or `"jump"` (`/`, `n`, `N`), or `"filter"` (narrow as you type).
- `columns`: `"auto"`, `1` or `2`. `width`, `height`: cells, or a share below 1.
- `on_select(row, ctx)`, `on_action(action, ctx)`, `on_close(reason)`, `on_marks(marked, ctx)`. `ctx` is `{ row, section, marked, query, handle }`.
- `esc = "close"`, `start` (a row id), `select_desc`, `free_keys`, `preview`, `renderer`.
- Layout: `section_style`, `row_columns`, `label_min`, `max_width`, `intro_title`, `intro_collapsed`.
- `parent` (`true` or a handle): draw the window inside the process of an open window instead of in a process of its own, see [stacked windows](stacked-windows.md). `ui.features.child_windows`.

## Examples

```lua frame size=48x11
require("opentui.ui").list({
  id = "docs.list",
  title = "Pick a target",
  intro = { "Move with j/k." },
  sections = {
    { id = "t", title = "Targets", rows = {
      { id = "wt", label = "working tree", hint = "3 files changed" },
      { id = "main", label = "origin/main", hint = "2 ahead", hl = "warn" },
      { id = "old", label = "release/1.0", disabled = true },
    } },
  },
  on_select = function(row) end,
})
```

```output
╭─────────────── Pick a target ────────────────╮
│▾ How to read this window                     │
│  Move with j/k.                              │
│                                              │
│▾ Targets  (3)                                │
│  • working tree  3 files changed             │
│  • origin/main   2 ahead                     │
│  • release/1.0                               │
│                                              │
│                                              │
╰── j/k move  J/K header  ⏎ select  q close ───╯
```

```lua frame size=48x9 keys=j,space,j,space
require("opentui.ui").list({
  id = "docs.marks",
  title = "Mark two rows",
  multi = true,
  keys = { { key = "t", desc = "tag", action = "tag" } },
  sections = { { id = "a", title = "Files", rows = {
    { id = "a", label = "a.lua" },
    { id = "b", label = "b.lua" },
    { id = "c", label = "c.lua" },
  } } },
  on_action = function(action, ctx) end,
})
```

```output
╭─────────────── Mark two rows ────────────────╮
│▾ Files  (3)                                  │
│  ● a.lua                                     │
│  ● b.lua                                     │
│    c.lua                                     │
│                                              │
│                                              │
│                                              │
╰────── j/k move  ␣ mark  t tag  q close ──────╯
```

```lua value
local ui = require("opentui.ui")
local ok, err = pcall(ui.list, { id = "bad", sections = { { id = "s", rows = { { label = "no id" } } } } })
return err
```

```output
sections[1].rows[1].id: expected non-empty string, got nil
```

## Errors

- A bad spec raises before anything opens. The message starts with the field path: `sections[1].rows[1].id: expected non-empty string, got nil`.
- An unknown field is `spec.name: unknown field`.
- A key on a standard navigation key (`j`, `k`, `q`, ...) is refused.
- A callback that throws becomes a notice. The window stays open.
- See [specs and errors](specs-and-errors.md).

## Feature flag

- `ui.features.groups`, `ui.features.search_filter`, `ui.features.esc`, `ui.features.start`, `ui.features.multi`, `ui.features.select_desc`, `ui.features.on_marks` for the optional fields.
