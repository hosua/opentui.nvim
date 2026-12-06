# handle.blur
<!-- type: handle -->
`h:blur()` gives the cursor back to the window the app was opened from. It is the other half of `h:focus()`, for an app opened with `modal = false`.

## Fields

- No arguments, no return value.
- Only acts while the cursor is in this window. In any other window it does nothing.
- The app has every key while it is focused, so the way out is a key of its own: put it in the spec's `keys` and call `h:blur()` from `on_action`.
- The cursor goes to the window that was current when the app opened. If that window is gone, to the previous window.

## Examples

```lua value
local entry = vim.fn.tempname() .. ".tsx"
vim.fn.writefile({ "export default function main() { return null }" }, entry)
local editor = vim.api.nvim_get_current_win()
local h = require("opentui.ui").app({
  id = "docs.blur",
  entry = entry,
  modal = false,
  keys = { { key = "<Tab>", desc = "editor", action = "back" } },
  on_action = function(action, ctx)
    if action == "back" then ctx.handle:blur() end
  end,
})
h:blur()
return vim.api.nvim_get_current_win() == editor
```

```output
true
```

```lua value
local entry = vim.fn.tempname() .. ".tsx"
vim.fn.writefile({ "export default function main() { return null }" }, entry)
local h = require("opentui.ui").app({ id = "docs.blur2", entry = entry, modal = false })
vim.cmd("vnew")
local here = vim.api.nvim_get_current_win()
h:blur() -- the cursor is not in the app: nothing moves
return vim.api.nvim_get_current_win() == here
```

```output
true
```

## Errors

- None. A window that is closed, or that does not have the cursor, is skipped.

## Feature flag

- `ui.features.app_modal`
