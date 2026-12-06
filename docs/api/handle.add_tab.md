# handle.add_tab
<!-- type: handle -->
`h:add_tab(tab)` puts a tab into a tabs window while it is open.

## Fields

- `tab`: `{ id, title, spec }` as in [ui.tabs](ui.tabs.md), plus `index` (where it goes, default last) and `select = true` (show it).
- At most 9 tabs. A tab id cannot contain a dot.
- Any other kind of window raises.

## Examples

```lua frame size=50x7
local h = require("opentui.ui").tabs({
  id = "docs.add_tab",
  title = "Tabs",
  tabs = { { id = "a", title = "One", spec = { rows = { { id = "x", label = "x" } } } } },
})
h:add_tab({ id = "b", title = "Two", spec = { rows = { { id = "y", label = "y" } } } })
```

```output
╭───────────────────── Tabs ─────────────────────╮
│ 1 One  2 Two                                   │
│────────────────────────────────────────────────│
│    x                                           │
│                                                │
│                                                │
╰── j/k move  l/h open/close  1-2 tab  q close ──╯
```

```lua frame size=50x7
local h = require("opentui.ui").tabs({
  id = "docs.add_tab2",
  title = "Tabs",
  tabs = { { id = "a", title = "One", spec = { rows = { { id = "x", label = "x" } } } } },
})
h:add_tab({ id = "n", title = "New", index = 1, select = true, spec = { rows = { { id = "z", label = "z" } } } })
```

```output
╭───────────────────── Tabs ─────────────────────╮
│ 1 New  2 One                                   │
│────────────────────────────────────────────────│
│    z                                           │
│                                                │
│                                                │
╰── j/k move  l/h open/close  1-2 tab  q close ──╯
```

## Errors

- `add_tab: not a tabs window`.
- A duplicate tab id, a dotted id and a tenth tab are refused.

## Feature flag

- `ui.features.tabs_dynamic`
