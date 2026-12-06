# opentui.rules
<!-- type: config -->
`setup({ rules = { ... } })` sets the eight rules: the house style as defaults you can turn off. Each is `true`, except `legend_position`, which is `"bottom"`, `"top"` or `"none"`.

## Fields

- `legend_position`: where the key legend sits. Default `"bottom"`.
- `icons`: keys as icons (⏎ ␣) instead of names (Enter Space). Default `true`.
- `contrast_guard`: keep text, key and description colours at `ui.min_contrast`. Off: the theme's own colours.
- `danger_confirm`: a `danger` key asks before it acts.
- `centered_title`: the title sits centred in the top border; off: left.
- `meaning_colors`: levels and highlight tokens colour the text.
- `error_modal`, `dialog_takeover`: only matter once `messages.enabled` is true; with both off the takeover never attaches.
- Precedence, first wins: the saved file written by [:OpenTUI settings](commands.settings.md), then `setup({ legend = { position, icons } })` (for the first two only, when written), then `setup({ rules })`, then the house style.
- An unknown rule or a wrong type raises with the path, `rules.<id>: ...`.

## Examples

```lua value
require("opentui").setup({ rules = { icons = false, legend_position = "top" } })
local settings = require("opentui.settings")
return { icons = settings.rule("icons"), legend_position = settings.rule("legend_position"), danger_confirm = settings.rule("danger_confirm") }
```

```output
{
  danger_confirm = true,
  icons = false,
  legend_position = "top"
}
```

```lua value
-- order: house style < rules < legend table < saved file
local settings = require("opentui.settings")
require("opentui").setup({ rules = { legend_position = "top" }, legend = { position = "none" } })
local from_legend = settings.rule("legend_position")
settings.set("legend_position", "bottom")
local from_file = settings.rule("legend_position")
settings.reset()
return { from_legend = from_legend, from_file = from_file, after_reset = settings.rule("legend_position") }
```

```output
{
  after_reset = "none",
  from_file = "bottom",
  from_legend = "none"
}
```

```lua value
local settings = require("opentui.settings")
local saved_off = settings.set("icons", false)
local file = vim.json.decode(table.concat(vim.fn.readfile(settings.path()), "\n"))
settings.set("icons", true)
local gone = vim.uv.fs_stat(settings.path()) == nil
settings.reset()
return { saved = file, back_to_default_removes_file = gone }
```

```output
{
  back_to_default_removes_file = true,
  saved = {
    icons = false
  }
}
```

```lua value
local ok, err = pcall(require("opentui").setup, { rules = { legend_position = "left" } })
return err
```

```output
rules.legend_position: expected "bottom", "top" or "none", got "left"
```

```lua value
local ok, err = pcall(require("opentui").setup, { rules = { sparkle = true } })
return err
```

```output
rules.sparkle: unknown field
```

## Errors

- `rules.legend_position: expected "bottom", "top" or "none", got "left"`.
- `rules.icons: expected boolean, got string`.
- `rules.sparkle: unknown field`.
- `rules: expected a table, got boolean`.

## Feature flag

- None.
