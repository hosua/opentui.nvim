# popup fallback
<!-- type: concept -->
When the binary is missing and cannot be built, or a spec says `renderer = "popup"`, the same spec opens through popup.nvim instead. The plugin code does not change.

## Fields

- `renderer = "auto"` (default) uses the binary when it exists, builds it when it can, and falls back otherwise. `"opentui"` and `"popup"` force a renderer.
- `:checkhealth opentui` says which renderer is active.
- A list opens through `popup.list_menu`: the same sections, rows, order and plugin keys, without folding, marks, search or live layout. Its legend is `popup.list_menu`'s own and ignores [legend](legend.md).
- `confirm`: `popup.confirm`. A choice's key answers at once, `⏎` answers the selected one, `j`/`k` move, `Esc` and `q` cancel. The footer lists the choices, your keys and `q/Esc cancel`.
- `input`: `vim.ui.input` (`inputsecret` for a secret). `validate` and `complete` still work.
- `form`: a `popup.list_menu` of the fields. A toggle flips and a choice cycles on `⏎` or `␣`.
- A table is a list menu of aligned text (`s` sorts). A tree is its visible rows. Tabs show the active tab and switch with `1`-`9`, `[` and `]`.
- popup.nvim has no preview pane: a window with one says so once.
- An app has no fallback. Without the binary it does not open, says why, and calls `on_close("error")`.

## Examples

```lua value popup
local ui = require("opentui.ui")
local h = ui.list({
  id = "docs.popup",
  renderer = "popup",
  title = "Pick",
  sections = { { id = "s", title = "Rows", rows = { { id = "a", label = "first" }, { id = "b", label = "second" } } } },
})
local lines = vim.api.nvim_buf_get_lines(vim.api.nvim_win_get_buf(vim.api.nvim_get_current_win()), 0, -1, false)
h:close()
return lines
```

```output
{ "Rows (2)", "  •    first", "  •    second", "" }
```

```lua value popup
local ui = require("opentui.ui")
local h = ui.confirm({
  id = "docs.popup.confirm",
  renderer = "popup",
  title = "Discard?",
  lines = { "init.lua" },
  choices = { { key = "y", label = "discard" }, { key = "n", label = "keep", default = true } },
})
local lines = vim.api.nvim_buf_get_lines(vim.api.nvim_win_get_buf(vim.api.nvim_get_current_win()), 0, -1, false)
h:close()
return lines
```

```output
{ "  init.lua", "  discard  ", "  keep  " }
```

```lua value popup
-- the choice: the binary is missing and cannot be built, so the popup renders it, and says why
local ui = require("opentui.ui")
local norm = require("opentui.spec").normalize({ id = "x", sections = {} })
return { ui.choose(norm, { bin_ok = false, can_build = false, popup_ok = true }) }
```

```output
{ "popup", "the binary is missing and cannot be built here (run :OpenTUI build; it needs bun)" }
```

## Errors

- `renderer: expected "auto", "opentui" or "popup", got "x"`.
- `cannot open the window. popup.nvim is not installed` when neither renderer can run.
- `using the popup renderer: the binary is missing and cannot be built here (run :OpenTUI build; it needs bun)`.

## Feature flag

- `ui.features.renderer`
