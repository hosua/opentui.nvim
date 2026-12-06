# handle.mark
<!-- type: handle -->
`h:mark(ids)` sets the marks from Lua. It is `h:update { marks = ids }`. It does not call `on_marks`.

## Fields

- `ids`: a list of row ids. The rows in the list are marked; the others are not.
- An id that is not a row is refused.

## Examples

```lua frame size=44x7
local h = require("opentui.ui").list({
  id = "docs.mark.frame",
  title = "Files",
  multi = true,
  sections = { { id = "f", title = "Files", rows = { { id = "a", label = "a.lua" }, { id = "b", label = "b.lua" } } } },
})
h:mark({ "b" })
```

```output
╭───────────────── Files ──────────────────╮
│▾ Files  (2)                              │
│    a.lua                                 │
│  ● b.lua                                 │
│                                          │
│                                          │
╰─ j/k move  J/K header  ␣ mark  q close ──╯
```

```lua value
local h = require("opentui.ui").list({
  id = "docs.mark",
  multi = true,
  sections = { { id = "f", title = "Files", rows = { { id = "a", label = "a.lua" }, { id = "b", label = "b.lua" } } } },
})
h:mark({ "b" })
return h:marks()
```

```output
{ "b" }
```

```lua value
local h = require("opentui.ui").list({
  id = "docs.mark2",
  multi = true,
  sections = { { id = "f", title = "Files", rows = { { id = "a", label = "a.lua" }, { id = "b", label = "b.lua" } } } },
})
h:mark({ "a", "b" })
h:mark({})
return h:marks()
```

```output
{}
```

## Errors

- A mark on an unknown row id raises with the patch path.

## Feature flag

- `ui.features.marks_read`
