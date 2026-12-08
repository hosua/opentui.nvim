# ui.table
<!-- type: function -->
`ui.table(spec)` shows rows in columns. `s` sorts, and the header shows `▴` or `▾`.

## Fields

- `id` (required), `title`, `columns`: `{ id, title, width, align, sort, fill }`. `align` is `"left"` or `"right"`; `fill = true` takes the width the other columns leave.
- `rows`: `{ id, cells = { [column id] = text }, sort = { [column id] = number }, hl, cell_hl, marked, disabled, data, children, expanded }`.
  - `sort` gives a number to order `"912 MB"` by.
  - `cell_hl = { mem = "warn" }` colours single cells by meaning.
  - `children` (rows, same shape) make a tree table. Siblings sort inside their parent.
- `sort = { column, dir }`: the start order. `s` cycles it (ascending, descending, none); `S` reverses it.
- `intro`: lines above the header. `empty`: the text of an empty table.
- `search`: `true` or `"jump"` (`/`, `n`, `N`), or `"filter"` (`ui.features.table_search_filter`): `/` narrows the rows as you type, with a query line (`/text`, `N of M`), `⏎` keeps the filter, `Esc` clears it, and a filter that leaves nothing shows `No matches`. In a tree table the rows above a match stay, open.
- `multi`, `keys`, `on_select`, `on_action`, `on_marks`, `preview`, `esc`, `select_desc`, `free_keys` work as in [ui.list](ui.list.md).
- `parent` (`true` or a handle): draw the window inside the process of an open window instead of in a process of its own, see [stacked windows](stacked-windows.md). `ui.features.child_windows`.

## Examples

```lua frame size=50x8
require("opentui.ui").table({
  id = "docs.procs",
  title = "Processes",
  columns = {
    { id = "pid", title = "pid", align = "right" },
    { id = "name", title = "name", fill = true },
    { id = "mem", title = "memory", align = "right" },
  },
  rows = {
    { id = "p1", cells = { pid = 4821, name = "nvim", mem = "912 MB" }, sort = { mem = 912 } },
    { id = "p2", cells = { pid = 77, name = "sshd", mem = "8 MB" }, sort = { mem = 8 } },
    { id = "p3", cells = { pid = 1203, name = "bun", mem = "140 MB" }, sort = { mem = 140 } },
  },
  keys = { { key = "x", desc = "kill", action = "kill", danger = true } },
})
```

```output
╭────────────────── Processes ───────────────────╮
│   pid  name                              memory│
│  4821  nvim                              912 MB│
│    77  sshd                                8 MB│
│  1203  bun                               140 MB│
│                                                │
│                                                │
╰─ j/k move  s sort  gg/G ends  x kill  q close ─╯
```

```lua frame size=50x8
require("opentui.ui").table({
  id = "docs.sorted",
  title = "Sorted by memory",
  columns = { { id = "name", title = "name", fill = true }, { id = "mem", title = "memory", align = "right" } },
  sort = { column = "mem", dir = "desc" },
  rows = {
    { id = "a", cells = { name = "sshd", mem = "8 MB" }, sort = { mem = 8 } },
    { id = "b", cells = { name = "nvim", mem = "912 MB" }, sort = { mem = 912 }, cell_hl = { mem = "warn" } },
    { id = "c", cells = { name = "bun", mem = "140 MB" }, sort = { mem = 140 } },
  },
})
```

```output
╭─────────────── Sorted by memory ───────────────╮
│  name                                  memory ▾│
│  nvim                                    912 MB│
│  bun                                     140 MB│
│  sshd                                      8 MB│
│                                                │
│                                                │
╰───── j/k move  s sort  gg/G ends  q close ─────╯
```

```lua value
local ok, err = pcall(require("opentui.ui").table, { id = "t", columns = { { id = "a", title = "a" } }, rows = { { id = "r", cells = { b = "x" } } } })
return err
```

```output
rows[1].cells.b: no such column
```

## Errors

- A cell for a column that does not exist: `rows[1].cells.b: no such column`.
- `columns` and `rows` must be lists. A duplicate row id (also across levels of a tree table) is refused.
- `sort.column` must be one of the columns.
- The other errors of [ui.list](ui.list.md) apply: unknown fields, bad keys, bad callbacks.

## Feature flag

- `ui.features.table_tree`, `ui.features.table_cell_hl`, `ui.features.preview_pane`, `ui.features.search`, `ui.features.table_search_filter`, `ui.features.range_marks`.
