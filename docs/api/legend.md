# legend
<!-- type: config -->
`setup({ legend = { ... } })` sets how every key legend is drawn, by the Lua floats and, through `mount`, by the host.

## Fields

- `legend.position`: `"bottom"` (the footer, default), `"top"` (the title's border row, after the title) or `"none"`.
- `legend.separator`: the text between two entries. Default two spaces. One line only.
- `legend.icons`: `true` writes keys as icons (`⏎ ␣ ⇥ ⌫`), `false` as names (`Enter Space Tab BS`).
- The key and description colours are the highlight groups `PopupKey` and `PopupFooter` (`OpenTUILegendKey`, `OpenTUILegendDesc`). Relink them to restyle; the module never writes a colour.
- A list in the popup fallback keeps `popup.list_menu`'s own legend and ignores these settings.
- The window is at least as wide as its legend, so the border never clips it.
- See [rule 07 legends](rule-07-legends.md) for what must be in the legend.

## Examples

```lua value
-- a focusable notice with keys: the legend sits in the footer
local n = require("opentui.ui").notice({ "Rebase in progress" }, {
  focusable = true,
  keys = { { key = "c", desc = "continue", action = "continue" } },
  on_action = function() end,
})
local cfg = vim.api.nvim_win_get_config(n.win)
local text = {}
for _, chunk in ipairs(cfg.footer or {}) do
  text[#text + 1] = chunk[1]
end
return table.concat(text)
```

```output
 c continue  q close
```

```lua value
require("opentui").setup({ legend = { position = "top", separator = " | ", icons = false } })
local n = require("opentui.ui").notice({ "Rebase in progress" }, {
  focusable = true,
  keys = { { key = "<CR>", desc = "go", action = "go" } },
  on_action = function() end,
})
local cfg = vim.api.nvim_win_get_config(n.win)
local text = {}
for _, chunk in ipairs(cfg.title or {}) do
  text[#text + 1] = chunk[1]
end
return { title = table.concat(text), footer = cfg.footer }
```

```output
{
  title = " Enter go | q close "
}
```

```lua value
local ok, err = pcall(require("opentui").setup, { legend = { position = "left" } })
return err
```

```output
legend.position: expected "bottom", "top" or "none", got "left"
```

## Errors

- `legend.position: expected "bottom", "top" or "none", got "left"`.
- `legend.separator: expected a one-line string`.
- `legend.icons: expected boolean, got string`.
- `legend.name: unknown field`.

## Feature flag

- `ui.features.legend_config`
