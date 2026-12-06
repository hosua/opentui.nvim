# handle.is_open
<!-- type: handle -->
`h:is_open()` says whether the window is still showing.

## Fields

- Returns a boolean.
- False after `h:close()`, after the user quits, and after the window is replaced by another with the same id.
- True while the binary is still being built for it.

## Examples

```lua value
local h = require("opentui.ui").list({ id = "docs.is_open", sections = { { id = "s", title = "S", rows = { { id = "a", label = "a" } } } } })
return h:is_open()
```

```output
true
```

```lua value
local h = require("opentui.ui").list({ id = "docs.is_open2", renderer = "popup", sections = { { id = "s", title = "S", rows = { { id = "a", label = "a" } } } } })
h:close()
vim.wait(300, function() return not h:is_open() end)
return h:is_open()
```

```output
false
```

## Errors

- None.

## Feature flag

- None.
