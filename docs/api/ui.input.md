# ui.input
<!-- type: function -->
`ui.input(spec)` asks for one line of text. `on_submit(text)` gets the text, or nil when cancelled.

## Fields

- `title`, `id`, `prompt` (the label), `default` (the starting text, one line).
- `on_submit(text)`: the text on `⏎`, nil on `Esc`.
- `validate(text)`: return a message to show under the field and refuse `⏎`, or nil when the text is fine.
- `complete(text)`: return a list of candidates; `⇥` cycles them.
- `secret = true`: the text is shown as bullets. A secret is never completed.
- `keys`, `on_action`: only chords (`<C-x>`, `<A-x>`) are accepted, because a plain key is text. See [keys table](keys.md).
- `width`, `height`, `renderer`, `modal`, `on_close`.

## Examples

```lua frame size=44x6
require("opentui.ui").input({
  title = "New branch",
  prompt = "Branch name",
  default = "feature/",
  on_submit = function(text) end,
})
```

```output
╭─────────────── New branch ───────────────╮
│                                          │
│  Branch name                             │
│  › feature/                              │
│                                          │
╰────────── ⏎ submit  esc cancel ──────────╯
```

```lua frame size=44x6 keys=a,b,left
require("opentui.ui").input({
  title = "Password",
  prompt = "Token",
  secret = true,
  on_submit = function(text) end,
})
```

```output
╭──────────────── Password ────────────────╮
│                                          │
│  Token                                   │
│  › ••                                    │
│                                          │
╰────────── ⏎ submit  esc cancel ──────────╯
```

```lua value
local ui = require("opentui.ui")
local ok, err = pcall(ui.input, { prompt = "Name", default = "one\ntwo", complete = function() end })
return err
```

```output
default: expected one line of text
```

## Errors

- `default: expected one line of text` when the default holds a newline.
- `complete: a secret is never completed` for `secret = true` with `complete`.
- `on_action: only with keys`.
- A plain key in `keys` is refused with the field path.

## Feature flag

- `ui.features.keys_all`
