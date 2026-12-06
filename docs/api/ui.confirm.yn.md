# ui.confirm.yn
<!-- type: function -->
`ui.confirm.yn(message, on_choice, opts)` asks a yes or no question. The default answer is No.

## Fields

- `message`: a string, or a list of lines.
- `on_choice(choice)`: `"y"`, `"n"`, or nil (`Esc`, `q`, closed).
- `opts`: any [ui.confirm](ui.confirm.md) field except `choices`, `lines` and `on_choice`. The title defaults to `Confirm`.
- A capital answers as its lowercase choice (`fold_case`).

## Examples

```lua frame size=40x9
require("opentui.ui").confirm.yn("Delete 3 files?", function(choice) end)
```

```output
╭────────────── Confirm ───────────────╮
│                                      │
│  Delete 3 files?                     │
│                                      │
│  y  yes                              │
│  n  no                               │
│                                      │
│                                      │
╰───── y yes  n no  esc/q cancel ──────╯
```

```lua frame size=44x10
require("opentui.ui").confirm.yn({ "Delete the branch?", "It is not merged." }, function(choice) end, {
  title = "Delete branch",
  level = "danger",
})
```

```output
╭──────────── ✖ Delete branch ─────────────╮
│                                          │
│  Delete the branch?                      │
│  It is not merged.                       │
│                                          │
│  y  yes                                  │
│  n  no                                   │
│                                          │
│                                          │
╰── y yes  n no  ⏎ select  esc/q cancel ───╯
```

```lua value
local ui = require("opentui.ui")
local ok, err = pcall(ui.confirm.yn, "Sure?", nil, { choices = {} })
return err
```

```output
opts.choices: not an option of confirm.yn (it sets its own)
```

## Errors

- `opts.choices: not an option of confirm.yn (it sets its own)`. The same for `opts.lines` and `opts.on_choice`.
- `message: expected a string or a list of strings` for any other message.

## Feature flag

- `ui.features.confirm_yn`
