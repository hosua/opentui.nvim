# handle.set_title
<!-- type: handle -->
`h:set_title(text, opts)` retitles the window.

## Fields

- `text`: the new title.
- `opts.danger = true` (a `ui.app` window): draws the title in the danger colour until the next call without `danger`.
- `h:set_title { danger = true }` changes only the colour.
- On an app, a plain retitle ends the warning, as the app's own `setTitle(text)` does.

## Examples

```lua frame size=40x6
local h = require("opentui.ui").list({
  id = "docs.title",
  title = "Branches",
  sections = { { id = "b", title = "Local", rows = { { id = "m", label = "main" } } } },
})
h:set_title("Branches (1)")
```

```output
╭──────────── Branches (1) ────────────╮
│▾ Local  (1)                          │
│  • main                              │
│                                      │
│                                      │
╰─── j/k move  J/K header  q close ────╯
```

```lua value
-- an app: the title turns danger until the next plain retitle
local entry = vim.fn.tempname() .. ".tsx"
vim.fn.writefile({ "export default function main() { return null }" }, entry)
local h = require("opentui.ui").app({ id = "docs.title2", title = "Files", entry = entry })
h:set_title("Delete 3 files?", { danger = true })
local first = { title = h.norm.title, danger = h.norm.danger }
h:set_title("Files")
return { first, { title = h.norm.title, danger = h.norm.danger } }
```

```output
{ {
    danger = true,
    title = "Delete 3 files?"
  }, {
    danger = false,
    title = "Files"
  } }
```

## Errors

- `patch.title: expected string, got ...` for a title that is not a string.
- `patch.danger: expected boolean`.
- `patch.danger: unknown field` on a window that is not an app.

## Feature flag

- `ui.features.app_danger_title`
