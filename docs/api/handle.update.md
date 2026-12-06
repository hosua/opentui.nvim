# handle.update
<!-- type: handle -->
`h:update(patch)` changes part of an open window. Every other handle method that changes content is a short form of it.

## Fields

- A list: `{ title, marks = { ids }, cursor = id, sections = { [id] = { rows = rows } } }`. A grouped section takes `{ groups = ... }`.
- A table or tree: `{ title, rows, sort, marks, cursor, intro, empty }`.
- Tabs: `{ title, active, tabs = { [id] = <that tab's patch> }, add_tab, remove_tab }`.
- A form: `{ title, values = { [field id] = value } }`.
- An app: `{ title, danger }`.
- Rows keep their cursor by id. The local copy changes at once, so [h:marks()](handle.marks.md) and a reopen see it.

## Examples

```lua frame size=44x8
local h = require("opentui.ui").list({
  id = "docs.update",
  title = "Branches",
  sections = { { id = "b", title = "Local", rows = { { id = "main", label = "main" } } } },
})
h:update({ title = "Branches (2)", sections = { b = { rows = { { id = "main", label = "main" }, { id = "dev", label = "dev" } } } } })
```

```output
╭────────────── Branches (2) ──────────────╮
│▾ Local  (2)                              │
│  • main                                  │
│  • dev                                   │
│                                          │
│                                          │
│                                          │
╰───── j/k move  J/K header  q close ──────╯
```

```lua value
local ui = require("opentui.ui")
local h = ui.list({ id = "docs.update2", sections = { { id = "s", title = "S", rows = { { id = "a", label = "a" } } } } })
local ok, err = pcall(h.update, h, { sections = { nope = { rows = {} } } })
return err
```

```output
sections.nope: no such section
```

## Errors

- `patch: expected a table, got nil`.
- `patch.title: expected string`; an unknown patch field is `patch.name: unknown field`.
- `sections.nope: no such section`, and `patch.cursor: no row with id "x"`.
- A section with groups wants `groups`, one with rows wants `rows`.

## Feature flag

- `ui.features.tabs_dynamic` for the tab patches.
