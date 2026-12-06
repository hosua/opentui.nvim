# handle.select_tab
<!-- type: handle -->
`h:select_tab(id)` shows another tab of a tabs window.

## Fields

- `id`: a tab id.
- Each tab keeps its cursor, folds, marks and sort.
- `on_tab` is not called for a change made from Lua.
- Any other kind of window raises.

## Examples

```lua frame size=44x7
local h = require("opentui.ui").tabs({
  id = "docs.select_tab",
  title = "Tabs",
  tabs = {
    { id = "a", title = "One", spec = { rows = { { id = "x", label = "x" } } } },
    { id = "b", title = "Two", spec = { rows = { { id = "y", label = "y" } } } },
  },
})
h:select_tab("b")
```

```output
╭────────────────── Tabs ──────────────────╮
│ 1 One  2 Two                             │
│──────────────────────────────────────────│
│    y                                     │
│                                          │
│                                          │
╰─────── j/k move  1-2 tab  q close ───────╯
```

```lua value
local ui = require("opentui.ui")
local h = ui.list({ id = "docs.select_tab2", sections = { { id = "s", title = "S", rows = { { id = "a", label = "a" } } } } })
local ok, err = pcall(h.select_tab, h, "a")
return err
```

```output
select_tab: not a tabs window
```

## Errors

- `select_tab: not a tabs window`.
- An unknown tab id is refused with the patch path.

## Feature flag

- `ui.features.tabs_dynamic`
