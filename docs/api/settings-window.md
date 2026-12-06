# settings-window
<!-- type: concept -->
The settings window is a `ui.form` with one field for each of the eight rules, drawn by the same host as every other window. It is opened by `:OpenTUI settings` or `require("opentui.settings_ui").open()`.

## Fields

- One field per rule, in this order: `legend_position`, `icons`, `contrast_guard`, `danger_confirm`, `centered_title`, `meaning_colors`, `error_modal`, `dialog_takeover`.
- `legend_position` is a `choice` (`bottom`, `top`, `none`); the other seven are `toggle`s. A toggle flips and a choice cycles on `⏎` or `␣`.
- Every field shows what it does as its hint line.
- A change applies to what is already drawn and is saved on the spot. See [commands.settings](commands.settings.md).
- Each field starts at the value in effect: the saved file, then `setup({ rules })`, then the house style. See [opentui.rules](opentui.rules.md).
- `settings_ui.spec(opts)` returns the form spec without opening it; `opts.on_saved(id, value, ok, err)` hears each save and `opts.renderer` forces `"popup"`.
- With no UI attached the form opens as the popup.nvim fallback. See [popup-fallback](popup-fallback.md).

## Examples

```lua frame size=110x12
require("opentui.settings_ui").open()
```

```output
╭───────────────────────────────────────────── OpenTUI settings ─────────────────────────────────────────────╮
│  • Legend position      ‹ bottom ›  Where the key legend sits: bottom border, top border or hidden         │
│  • Key icons            [x] on  Key icons (⏎ ␣) instead of names (Enter Space)                             │
│  • Contrast guard       [x] on  Keep muted text at 4.5:1 (off: the theme's own colours)                    │
│  • Confirm danger keys  [x] on  A danger key asks before it acts                                           │
│  • Centred title        [x] on  The title sits centred in the top border                                   │
│  • Meaning colours      [x] on  Levels and hl tokens colour the text                                       │
│  • Error modal          [x] on  Errors in a modal that waits for a key (needs messages.enabled)            │
│  • Dialog takeover      [x] on  Built-in prompts drawn by the core (needs messages.enabled)                │
│                                                                                                            │
│                                                                                                            │
╰───────────────────────── j/k move  ⏎/␣ next  h/l cycle  C-s submit  esc/q cancel ──────────────────────────╯
```

```lua value
local spec = require("opentui.settings_ui").spec()
local out = {}
for _, f in ipairs(spec.fields) do
  out[#out + 1] = f.id .. " " .. f.type .. " " .. tostring(f.value)
end
return out
```

```output
{ "legend_position choice bottom", "icons toggle true", "contrast_guard toggle true", "danger_confirm toggle true", "centered_title toggle true", "meaning_colors toggle true", "error_modal toggle true", "dialog_takeover toggle true" }
```

```lua value
local settings = require("opentui.settings")
local heard
local spec = require("opentui.settings_ui").spec({
  on_saved = function(id, value, ok) heard = { id = id, value = value, saved = ok } end,
})
spec.on_change("meaning_colors", false)
local now = settings.rule("meaning_colors")
settings.reset()
return { heard = heard, rule_now = now, rule_after_reset = settings.rule("meaning_colors") }
```

```output
{
  heard = {
    id = "meaning_colors",
    saved = true,
    value = false
  },
  rule_after_reset = true,
  rule_now = false
}
```

## Errors

- A value the form cannot hold raises with the field path, for example `rules.legend_position: expected "bottom", "top" or "none", got "left"`.
- A failed save shows once as a warning and the window stays open.

## Feature flag

- None.
