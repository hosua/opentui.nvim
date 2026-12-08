# opentui.setup
<!-- type: config -->
`require("opentui").setup(opts)` is optional: every entry point resolves the config on first use. Call it to change a default.

## Fields

- `bin`: path of the compiled binary. Default `<plugin>/bin/opentui-nvim`.
- `auto_build` (default true): rebuild when the binary is missing or older than the TS sources.
- `notify` (default true).
- `trim_heap` (default true): 300 ms after a window closed, run a full Lua collection and `malloc_trim(0)`, so the memory the window and its plugin freed goes back to the OS (glibc on Linux; elsewhere nothing happens). See [memory](../memory.md).
- `float = { width = 0.92, height = 0.92 }`: size of the floating terminal, a share of the editor (at most 1) or cells.
- `ui.min_contrast` (default 4.5): the smallest contrast ratio of text, key and description colours against the window background. 0 turns the guard off.
- `messages = { enabled = false, set_cmdheight = false, timeout_ms = 4000 }`: see [messages](messages.md).
- `legend = { position, separator, icons }`: see [legend](legend.md).
- `rules = { legend_position, icons, contrast_guard, danger_confirm, centered_title, meaning_colors, error_modal, dialog_takeover }`: the eight toggles, see [opentui.rules](opentui.rules.md). `:OpenTUI settings` saves over them.
- `icons = { warn = "⚠", danger = "✖", info = "", ok = "" }`: see [levels](levels.md).
- An unknown top-level key warns. An unknown key in `legend` or `icons`, or a wrong type, raises with the field path.

## Examples

```lua value
require("opentui").setup({ ui = { min_contrast = 7 }, float = { width = 0.8 } })
local cfg = require("opentui.config").get()
return { min_contrast = cfg.ui.min_contrast, float = cfg.float, auto_build = cfg.auto_build }
```

```output
{
  auto_build = true,
  float = {
    height = 0.92,
    width = 0.8
  },
  min_contrast = 7
}
```

```lua value
-- messages stay off unless asked for
return require("opentui.config").get().messages
```

```output
{
  enabled = false,
  set_cmdheight = false,
  timeout_ms = 4000
}
```

```lua value
local ok, err = pcall(require("opentui").setup, { icons = { warn = 5 } })
return err
```

```output
icons.warn: expected a one-line string, got 5
```

## Errors

- `icons.warn: expected a one-line string, got 5`.
- `legend.position: expected "bottom", "top" or "none", got ...`.
- `unknown config key(s): name` is a warning, not an error.

## Feature flag

- `ui.features.legend_config`, `ui.features.levels`.
