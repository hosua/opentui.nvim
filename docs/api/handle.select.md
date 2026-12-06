# handle.select
<!-- type: handle -->
`h:select(id)` moves the cursor to the row `id`. In a tabs window it moves the active tab's cursor.

## Fields

- `id`: a row id.
- The cursor is a highlight, so a text frame cannot show it. The example presses `␣`, which marks the row the cursor is on.
- A dialog or an app has no rows and raises.
- The list spec's `start` field sets the first position.

## Examples

```lua frame size=44x8 keys=space
-- the cursor is a highlight a text frame cannot show; ␣ marks the row it is on
local h = require("opentui.ui").list({
  id = "docs.select",
  title = "Pick",
  multi = true,
  sections = { { id = "s", title = "Rows", rows = { { id = "a", label = "first" }, { id = "b", label = "second" }, { id = "c", label = "third" } } } },
})
h:select("c")
```

```output
╭────────────────── Pick ──────────────────╮
│▾ Rows  (3)                               │
│    first                                 │
│    second                                │
│  ● third                                 │
│                                          │
│                                          │
╰─ j/k move  J/K header  ␣ mark  q close ──╯
```

```lua value
local ui = require("opentui.ui")
local h = ui.list({ id = "docs.select2", sections = { { id = "s", title = "S", rows = { { id = "a", label = "a" } } } } })
local ok, err = pcall(h.select, h, "zzz")
return err
```

```output
patch.cursor: no row with id "zzz"
```

## Errors

- `patch.cursor: no row with id "zzz"`.
- `select: a confirm has no rows`.

## Feature flag

- `ui.features.start`
