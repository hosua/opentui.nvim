# handle.remove_tab
<!-- type: handle -->
`h:remove_tab(id)` takes a tab out of a tabs window while it is open.

## Fields

- `id`: a tab id.
- The active tab moves to its right neighbour, else its left, without an `on_tab` call.
- The last tab cannot go.
- Any other kind of window raises.

## Examples

```lua frame size=50x7
local h = require("opentui.ui").tabs({
  id = "docs.remove_tab",
  title = "Tabs",
  tabs = {
    { id = "a", title = "One", spec = { rows = { { id = "x", label = "x" } } } },
    { id = "b", title = "Two", spec = { rows = { { id = "y", label = "y" } } } },
  },
})
h:remove_tab("a")
```

```output
╭───────────────────── Tabs ─────────────────────╮
│ 1 Two                                          │
│────────────────────────────────────────────────│
│    y                                           │
│                                                │
│                                                │
╰────── j/k move  l/h open/close  q close ───────╯
```

```lua value
local h = require("opentui.ui").tabs({
  id = "docs.remove_tab2",
  tabs = { { id = "a", title = "One", spec = { rows = { { id = "x", label = "x" } } } } },
})
local ok, err = pcall(h.remove_tab, h, "a")
return err
```

```output
patch.remove_tab: "a" is the only tab: a tabs window keeps at least one
```

## Errors

- `remove_tab: not a tabs window`.
- Removing the last tab is refused.

## Feature flag

- `ui.features.tabs_dynamic`
