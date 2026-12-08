# ui.preview
<!-- type: function -->
`ui.preview(spec)` shows a flat list whose preview pane is always there. The pane shows what `on_preview(row, cb)` gives for the row under the cursor, after a 120 ms pause.

## Fields

- `id` (required), `title`, `rows`: `{ id, label, hint, hl, marked, disabled, data }`.
- `position`: `"right"` (default) or `"bottom"`. `size`: a share between 0.2 and 0.7.
- `on_preview(row, cb)` (required): answers with `cb(...)`:
  - lines: `{ "a", "b" }`, or `{ lines, lang }`.
  - `{ file = path }`: read and coloured by filetype, the first 400 lines.
  - `{ diff = text }`: unified diff, coloured by meaning.
  - `{ markdown = text }` and `{ styled = { "plain", { { "deleted ", "danger" }, { "cwd" } } } }`.
  - `cb(nil, message)`: an error line.
- `p` shows or hides the pane. `C-f` and `C-b` scroll it.
- A window narrower than the pane needs draws the list alone. An answer for a row the cursor already left is dropped.
- The other fields are those of [ui.list](ui.list.md). `preview = { position, size, on_preview, body_first }` also works on a list, table and tree.
- `parent` (`true` or a handle): draw the window inside the process of an open window instead of in a process of its own, see [stacked windows](stacked-windows.md). `ui.features.child_windows`.

## Examples

```lua frame size=72x9 keys=j
require("opentui.ui").preview({
  id = "docs.preview",
  title = "Pick a file",
  rows = { { id = "a", label = "a.lua" }, { id = "b", label = "b.lua" } },
  on_preview = function(row, cb)
    cb({ "-- " .. row.label, "return {}" })
  end,
})
```

```output
╭──────────────────────────── Pick a file ─────────────────────────────╮
│    a.lua                             │ b.lua                         │
│    b.lua                             │-- b.lua                       │
│                                      │return {}                      │
│                                      │                               │
│                                      │                               │
│                                      │                               │
│                                      │                               │
╰──── j/k move  J/K top level  l/h open/close  p preview  q close ─────╯
```

```lua frame size=72x9 keys=j
require("opentui.ui").preview({
  id = "docs.diff",
  title = "Changes",
  rows = { { id = "a", label = "a.lua" } },
  on_preview = function(row, cb)
    cb({ diff = "@@ -1,2 +1,2 @@\n-old line\n+new line\n context" })
  end,
})
```

```output
╭────────────────────────────── Changes ───────────────────────────────╮
│    a.lua                             │ a.lua                         │
│                                      │@@ -1,2 +1,2 @@                │
│                                      │-old line                      │
│                                      │+new line                      │
│                                      │ context                       │
│                                      │                               │
│                                      │                               │
╰──── j/k move  J/K top level  l/h open/close  p preview  q close ─────╯
```

```lua value
local ok, err = pcall(require("opentui.ui").preview, { id = "p", rows = { { id = "a", label = "a" } } })
return err
```

```output
spec.on_preview: expected function, got nil
```

## Errors

- `spec.on_preview: expected function, got nil` when it is missing.
- `preview.position: expected "right" or "bottom"`.
- `preview.size: expected a fraction between 0.2 and 0.7`.
- A window narrower than 28 cells says `window too small` with the size it needs.

## Feature flag

- `ui.features.preview_pane`, `ui.features.preview_markdown`, `ui.features.preview_body_first`.
