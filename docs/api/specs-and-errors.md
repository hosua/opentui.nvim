# specs and errors
<!-- type: concept -->
Every window is declared as a plain Lua table, a spec. A bad spec raises before anything opens, and the message names the field.

## Fields

- The path comes first: `sections[2].rows[5].id: expected non-empty string, got nil`. Lists are indexed from 1 (`rows[5]`), tables by name (`cells.mem`).
- The message says what was expected and what was given.
- Unknown fields are refused: `spec.name: unknown field`. A typo never passes silently.
- A spec is validated into a local copy. Callbacks and row `data` stay in Lua; the host gets a wire form with no functions.
- `ui.features` says which optional fields exist, so a plugin can check instead of catching the error.
- Callbacks (`on_select`, `on_action`, `on_choice`, ...) that throw become a notice. The window stays open.
- Patches (`h:update`, `h:set_rows`, ...) are validated the same way, with the path `patch.`.
- Errors from a handle call and from a function that takes a spec both raise with `error(msg, 0)`: catch them with `pcall`.

## Examples

```lua value
local ui = require("opentui.ui")
local ok, err = pcall(ui.list, {
  id = "docs.errors",
  sections = { { id = "s", title = "S", rows = { { id = "a", label = "a" }, { label = "b" } } } },
})
return err
```

```output
sections[1].rows[2].id: expected non-empty string, got nil
```

```lua value
local ui = require("opentui.ui")
local ok, err = pcall(ui.list, { id = "docs.errors2", sections = {}, colour = "red" })
return err
```

```output
spec.colour: unknown field
```

```lua value
local ui = require("opentui.ui")
local ok, err = pcall(ui.confirm, { title = "Go?", choices = { { key = "y", label = "yes" }, { key = "y", label = "again" } } })
return err
```

```output
choices[2].key: duplicate key "y" (first used at choices[1])
```

## Errors

- A spec that is not a table: `spec: expected a table, got string`.
- A duplicate id: `sections[1].rows[2].id: duplicate row id "a" (first used at ...)`.
- A wrong type: `title: expected string, got number`.
- A callback that is not a function: `on_select: expected function, got string`.

## Feature flag

- Use `ui.features.<name>` to test for an optional field before setting it.
