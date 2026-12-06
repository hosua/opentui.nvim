# handle.marks
<!-- type: handle -->
`h:marks()` returns the ids of the rows marked right now, in the order they were marked. A copy: change it freely.

## Fields

- Returns a list of row ids. The active tab's, in a tabs window.
- Marks come from `␣` and from [h:mark](handle.mark.md).
- `on_marks(marked, ctx)` runs at the moment the user changes a mark; `ctx.marked` carries the same list in every callback.
- The popup fallback has no marking: it answers with the rows that started marked.
- A dialog or an app has no rows and raises.

## Examples

```lua value
local h = require("opentui.ui").list({
  id = "docs.marks",
  multi = true,
  sections = { { id = "f", title = "Files", rows = { { id = "a", label = "a", marked = true }, { id = "b", label = "b" } } } },
})
return h:marks()
```

```output
{ "a" }
```

```lua value
local ui = require("opentui.ui")
local h = ui.confirm({ id = "docs.marks2", choices = { { key = "y", label = "yes" } } })
local ok, err = pcall(h.marks, h)
return err
```

```output
marks: a confirm has no rows
```

## Errors

- `marks: a confirm has no rows`.

## Feature flag

- `ui.features.marks_read`, `ui.features.on_marks`.
