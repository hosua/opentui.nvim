# ui.confirm.sync
<!-- type: function -->
`ui.confirm.sync(spec)` blocks until the confirm is answered and returns the key, or nil when cancelled. It works from a mapping or `:lua`.

## Fields

- `spec`: the fields of [ui.confirm](ui.confirm.md). `on_choice` is still called.
- Return value: the key string, or nil.
- While it waits, the window is redrawn and answers its keys. `C-c` does nothing; `q` and `Esc` cancel.
- With no UI attached (headless, a script, CI) it does not wait and opens nothing. It returns the key of the `default` choice, nil when none is.
- Prefer `on_choice` when you can: a blocking call freezes everything else.

## Examples

```lua value
-- headless: nobody can answer, so the default choice is the answer
local ui = require("opentui.ui")
return ui.confirm.sync({
  title = "Overwrite?",
  choices = { { key = "y", label = "yes" }, { key = "n", label = "no", default = true } },
})
```

```output
n
```

```lua value
-- no default choice: nil
local ui = require("opentui.ui")
local answer = ui.confirm.sync({
  title = "Pick",
  choices = { { key = "a", label = "a" }, { key = "b", label = "b" } },
})
return answer == nil
```

```output
true
```

## Errors

- `spec: expected a table, got string` when the spec is not a table.
- The errors of [ui.confirm](ui.confirm.md) for a bad spec.

## Feature flag

- `ui.features.confirm_sync`
