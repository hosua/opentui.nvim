# colours and contrast
<!-- type: concept -->
Windows use theme tokens, never hex, and every text colour is kept readable against the window background.

## Fields

- A colour is a token such as `danger` or `dim`. See [theme](theme.md). A plugin that needs a colour names a token.
- `ui.min_contrast` (default 4.5) is the smallest WCAG contrast ratio of text, key and description colours against the background. 0 turns the guard off.
- Below the minimum a colour is blended toward the text colour in 5% steps until it passes. When even the text colour falls short, the answer is black or white, whichever is further from the background.
- The window title and a danger title keep their hue: the guard moves the lightness, so red stays red.
- Dim and disabled rows reach the same ratio. So does the selected row.
- Diff tokens (`add`, `remove`, `change`, `hunk`) are kept at the same ratio.
- Level glyphs use text groups the guard also checks. See [levels](levels.md).
- The guard recomputes on `ColorScheme`, so a theme switch updates open windows.

## Examples

```lua value
local color = require("opentui.color")
return { black_on_white = color.contrast("#000000", "#ffffff"), grey_on_white = math.floor(color.contrast("#999999", "#ffffff") * 100) / 100 }
```

```output
{
  black_on_white = 21,
  grey_on_white = 2.84
}
```

```lua value
-- a grey that fails 4.5:1 on white is darkened until it passes
local color = require("opentui.color")
local fixed, changed = color.guard("#999999", "#ffffff", "#000000", 4.5)
return { fixed = fixed, changed = changed, ratio_ok = color.contrast(fixed, "#ffffff") >= 4.5 }
```

```output
{
  changed = true,
  fixed = "#737373",
  ratio_ok = true
}
```

```lua value
local color = require("opentui.color")
local same, changed = color.guard("#999999", "#ffffff", "#000000", 0)
return { colour = same, changed = changed }
```

```output
{
  changed = false,
  colour = "#999999"
}
```

## Errors

- `ui.min_contrast` must be a number; a wrong type raises from `setup` with the field path.
- A theme whose own text is unreadable is rescued with black or white, not refused.

## Feature flag

- None.
