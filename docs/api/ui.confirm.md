# ui.confirm
<!-- type: function -->
`ui.confirm(spec)` asks a question with a few choices. `on_choice(key)` gets the key of the choice, or nil when the dialog was cancelled.

## Fields

- `title`, `id`, `lines`: the text, a list of lines.
- `choices` (required): a non-empty list of `{ key, label, default }`. At most one `default`; it starts selected.
- `on_choice(key)`: the key, or nil on `Esc` and `q`.
- `danger = true`: the title and the non-default choices are drawn in the danger colour. It is the same as `level = "danger"`.
- `level`: `"plain"`, `"info"`, `"warn"`, `"danger"`, `"ok"`. See [levels](levels.md).
- `fold_case = true`: a capital answers as its lowercase choice (caps lock).
- `keys`, `on_action`: extra keys, see [keys table](keys.md).
- `width`, `height`, `renderer`, `modal`, `on_close`.
- `parent` (`true` or a handle): draw the window inside the process of an open window instead of in a process of its own, see [stacked windows](stacked-windows.md). `ui.features.child_windows`.

## Examples

```lua frame size=44x10
require("opentui.ui").confirm({
  title = "Discard changes",
  danger = true,
  lines = { "lua/mappings.lua", "This cannot be undone." },
  choices = { { key = "y", label = "discard" }, { key = "n", label = "keep", default = true } },
  on_choice = function(key) end,
})
```

```output
╭─────────── ✖ Discard changes ────────────╮
│                                          │
│  lua/mappings.lua                        │
│  This cannot be undone.                  │
│                                          │
│  y  discard                              │
│  n  keep                                 │
│                                          │
│                                          │
╰──── y discard  n keep  esc/q cancel ─────╯
```

```lua frame size=44x10
require("opentui.ui").confirm({
  title = "Save first?",
  level = "warn",
  lines = { "init.lua has changes." },
  choices = { { key = "s", label = "save" }, { key = "d", label = "discard" }, { key = "c", label = "cancel", default = true } },
  on_choice = function(key) end,
})
```

```output
╭───────────── ⚠ Save first? ──────────────╮
│                                          │
│  init.lua has changes.                   │
│                                          │
│  s  save                                 │
│  d  discard                              │
│  c  cancel                               │
│                                          │
│                                          │
╰──── s save  d discard  esc/q cancel ─────╯
```

```lua value
local ui = require("opentui.ui")
local ok, err = pcall(ui.confirm, { choices = { { key = "j", label = "down" } } })
return err
```

```output
choices[1].key: "j" moves or cancels the dialog and cannot answer it
```

## Errors

- `choices: expected a non-empty list, got nil` when there are no choices.
- A choice on `j`, `k`, `⏎`, `Esc` or an arrow is refused: the dialog owns them.
- A duplicate key and a second `default` are refused with the field path.
- `danger = true` with another `level` is refused.

## Feature flag

- `ui.features.levels`, `ui.features.confirm_sync`, `ui.features.confirm_yn`, `ui.features.keys_all`.
