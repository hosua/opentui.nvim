# ui.form
<!-- type: function -->
`ui.form(spec)` shows a few settings to edit. `on_submit(values)` gets `{ [field id] = value }`.

## Fields

- `title`, `id`, `fields` (required, a non-empty list).
- Field: `{ id, label, type, value, hint }`. `id` and `label` are required. The type is `text` (default), `toggle`, `choice` or `number`.
  - `choice` takes `choices`, a non-empty list of strings.
  - `number` takes `min` and `max`.
- `on_change(id, value)`: every change.
- `on_submit(values)`: on `C-s`. `Esc` cancels.
- A toggle flips and a choice cycles on `⏎` or `␣`. Text and number fields edit in place.
- `keys`, `on_action`: chords only. See [keys table](keys.md).
- `width`, `height`, `renderer`, `modal`, `on_close`.
- `parent` (`true` or a handle): draw the window inside the process of an open window instead of in a process of its own, see [stacked windows](stacked-windows.md). `ui.features.child_windows`.

## Examples

```lua frame size=46x10
require("opentui.ui").form({
  title = "Settings",
  fields = {
    { id = "auto", label = "Autosave", type = "toggle", value = true },
    { id = "mode", label = "Mode", type = "choice", choices = { "fast", "safe" }, value = "safe" },
    { id = "retries", label = "Retries", type = "number", value = 3, min = 0, max = 10 },
    { id = "name", label = "Name", value = "main" },
  },
  on_submit = function(values) end,
})
```

```output
╭───────────────── Settings ─────────────────╮
│  • Autosave  [x] on                        │
│  • Mode      ‹ safe ›                      │
│  • Retries   3                             │
│  • Name      main                          │
│                                            │
│                                            │
│                                            │
│                                            │
╰─── ⏎/␣ toggle  C-s submit  esc/q cancel ───╯
```

```lua frame size=46x10 keys=j,return
require("opentui.ui").form({
  title = "Settings",
  fields = {
    { id = "auto", label = "Autosave", type = "toggle", value = true },
    { id = "wrap", label = "Wrap", type = "toggle", value = false },
  },
  on_submit = function(values) end,
})
```

```output
╭───────────────── Settings ─────────────────╮
│  • Autosave  [x] on                        │
│  • Wrap      [x] on                        │
│                                            │
│                                            │
│                                            │
│                                            │
│                                            │
│                                            │
╰─── ⏎/␣ toggle  C-s submit  esc/q cancel ───╯
```

```lua value
local ui = require("opentui.ui")
local ok, err = pcall(ui.form, { fields = { { id = "n", label = "Count", type = "number", value = 11, max = 10 } } })
return err
```

```output
fields[1].value: 11 is outside min/max
```

## Errors

- `fields: expected a non-empty list, got nil`.
- `fields[1].label: expected non-empty string, got nil`.
- `fields[1].type: expected one of text, toggle, choice, number, got ...`.
- `fields[1].value: 11 is outside min/max` when a number is out of range.
- A duplicate field id and a `choices` list on a non-choice field are refused.

## Feature flag

- `ui.features.form_tab` for a form inside `ui.tabs`.
