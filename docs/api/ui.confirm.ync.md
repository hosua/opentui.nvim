# ui.confirm.ync
<!-- type: function -->
`ui.confirm.ync(message, on_choice, opts)` is [ui.confirm.yn](ui.confirm.yn.md) with a third choice, cancel.

## Fields

- `message`, `opts`: as in `ui.confirm.yn`.
- `on_choice(choice)`: `"y"`, `"n"`, `"c"`, or nil. The default answer is No.

## Examples

```lua frame size=44x9
require("opentui.ui").confirm.ync("Save changes to init.lua?", function(choice) end, { title = "Unsaved" })
```

```output
╭──────────────── Unsaved ─────────────────╮
│                                          │
│  Save changes to init.lua?               │
│                                          │
│  y  yes                                  │
│  n  no                                   │
│  c  cancel                               │
│                                          │
╰── y yes  n no  c cancel  esc/q cancel ───╯
```

```lua frame size=44x9
require("opentui.ui").confirm.ync("Save changes?", function(choice) end, { level = "warn", title = "Unsaved" })
```

```output
╭─────────────── ⚠ Unsaved ────────────────╮
│                                          │
│  Save changes?                           │
│                                          │
│  y  yes                                  │
│  n  no                                   │
│  c  cancel                               │
│                                          │
╰── y yes  n no  c cancel  esc/q cancel ───╯
```

## Errors

- The errors of [ui.confirm.yn](ui.confirm.yn.md).

## Feature flag

- `ui.features.confirm_yn`
