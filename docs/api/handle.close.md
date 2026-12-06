# handle.close
<!-- type: handle -->
`h:close(reason)` closes the window. `on_close(reason)` runs once.

## Fields

- `reason`: `"quit"` (default) or `"select"`; any string is passed to `on_close`.
- It hides the float and returns the cursor to the window the list was opened from at once, so `ctx.handle:close("select")` can be followed by opening a file.
- Closing a window twice does nothing the second time.
- A window still waiting for the binary to build is cancelled.

## Examples

```lua value
local reasons = {}
local h = require("opentui.ui").list({
  id = "docs.close",
  sections = { { id = "s", title = "S", rows = { { id = "a", label = "a" } } } },
  on_close = function(reason) reasons[#reasons + 1] = reason end,
})
h:close("select")
vim.wait(100, function() return #reasons > 0 end)
return reasons
```

```output
{ "select" }
```

```lua value
local h = require("opentui.ui").list({ id = "docs.close2", renderer = "popup", sections = { { id = "s", title = "S", rows = { { id = "a", label = "a" } } } } })
h:close()
h:close()
vim.wait(300, function() return not h:is_open() end)
return h:is_open()
```

```output
false
```

## Errors

- None. A second `close` is ignored.

## Feature flag

- None.
