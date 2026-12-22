# handle.set_rows
<!-- type: handle -->
`h:set_rows(...)` replaces rows. The cursor stays on its row id.

## Fields

- A list: `h:set_rows(section_id, rows)`. For a grouped section: `h:set_rows(section_id, groups)`.
- A table or tree: `h:set_rows(rows)`.
- Tabs: `h:set_rows(tab_id, rows)`, or `h:set_rows(tab_id, section_id, rows)` for a tab that is a list.
- `rows` may be the string `"loading"` for a list section until the rows arrive.
- A dialog or an app has no rows and raises.

## Examples

```lua frame size=44x8
local h = require("opentui.ui").list({
  id = "docs.set_rows",
  title = "Targets",
  sections = { { id = "t", title = "Targets", rows = "loading" } },
})
h:set_rows("t", { { id = "a", label = "origin/main" }, { id = "b", label = "origin/dev" } })
```

```output
╭──────────────── Targets ─────────────────╮
│▾ Targets  (2)                            │
│  • origin/main                           │
│  • origin/dev                            │
│                                          │
│                                          │
│                                          │
╰───── j/k move  J/K header  q close ──────╯
```

```lua frame size=44x8
local h = require("opentui.ui").table({
  id = "docs.set_rows_table",
  title = "Jobs",
  columns = { { id = "name", title = "name", fill = true } },
  rows = { { id = "1", cells = { name = "build" } } },
})
h:set_rows({ { id = "1", cells = { name = "build" } }, { id = "2", cells = { name = "test" } } })
```

```output
╭────────────────── Jobs ──────────────────╮
│  name                                    │
│  build                                   │
│  test                                    │
│                                          │
│                                          │
│                                          │
╰─────── j/k move  s sort  q close ────────╯
```

## Errors

- `sections.x: no such section` for an unknown section.
- `set_rows: a confirm has no rows`, and the same for `input`, `form` and `app`.
- A row error carries the row path, as in [ui.list](ui.list.md).

## Feature flag

- None.
