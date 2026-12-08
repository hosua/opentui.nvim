# ui.input
<!-- type: function -->
`ui.input(spec)` asks for one line of text. `on_submit(text)` gets the text, or nil when cancelled.

## Fields

- `title`, `id`, `prompt` (the label), `default` (the starting text, one line).
- `on_submit(text)`: the text on `⏎`, nil on `Esc`.
- `validate(text)`: return a message to show under the field and refuse `⏎`, or nil when the text is fine.
- `complete(text)`: return a list of candidates; `⇥` cycles them.
- `secret = true`: the text is shown as bullets. A secret is never completed.
- `history`: `↑` steps back through earlier entries, `↓` forward again and, past the newest, back to what was typed. A string is an id: the entries are kept in `stdpath("state")/opentui/history/<id>.json` (newest first, at most 100, written atomically), and every submitted text is added. A list of strings is used as given and not saved. A secret has no history. The `popup` fallback has none: the command line keeps its own.
- `keys`, `on_action`: only chords (`<C-x>`, `<A-x>`) are accepted, because a plain key is text. See [keys table](keys.md).
- `width`, `height`, `renderer`, `modal`, `on_close`.
- `parent` (`true` or a handle): draw the window inside the process of an open window instead of in a process of its own, see [stacked windows](stacked-windows.md). `ui.features.child_windows`.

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

```lua frame size=44x6 keys=up,up
require("opentui.ui").input({
  title = "Search",
  prompt = "Find",
  history = { "newest", "middle", "oldest" },
  on_submit = function(text) end,
})
```

```output
╭───────────────── Search ─────────────────╮
│                                          │
│  Find                                    │
│  › middle                                │
│                                          │
╰─── ⏎ submit  ↑/↓ history  esc cancel ────╯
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
- `history: a secret is never kept in a history`, and `history` is refused with a bad id or a type that is neither a string nor a list.
- `on_action: only with keys`.
- A plain key in `keys` is refused with the field path.

## Feature flag

- `ui.features.keys_all`, `ui.features.input_history`.
