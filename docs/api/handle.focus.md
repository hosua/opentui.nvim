# handle.focus
<!-- type: handle -->
`h:focus()` moves focus into the window and back into terminal mode, also right after a notice or a confirm closed.

## Fields

- No arguments, no return value.
- Those floats hand focus on by themselves a moment after the call that closed them. `focus` takes the window now, again once the loop has run, and once more after a short wait. Each look does nothing when the window already has the cursor in terminal mode.
- Opening the same spec again calls it for you.

## Examples

```lua value
local h = require("opentui.ui").list({ id = "docs.focus", sections = { { id = "s", title = "S", rows = { { id = "a", label = "a" } } } } })
h:focus()
return h:is_open()
```

```output
true
```

```lua value
local ui = require("opentui.ui")
local spec = { id = "docs.focus2", sections = { { id = "s", title = "S", rows = { { id = "a", label = "a" } } } } }
local first = ui.list(spec)
local second = ui.list(spec)
return first == second
```

```output
true
```

## Errors

- None. A window that is gone is skipped.

## Feature flag

- None.
