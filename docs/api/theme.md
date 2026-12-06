# theme
<!-- type: concept -->
Windows are drawn with colour tokens read from Neovim's highlight groups. Plugin code names a token and never writes a hex colour.

## Fields

- Tokens: `bg`, `fg`, `border`, `select_bg`, `select_fg`, `dim`, `title`, `section`, `key`, `desc`, `label`, `mode`, `bullet`, `match`, `danger`, `warn`, `ok`, `info`, and the diff tokens `add`, `remove`, `change`, `hunk`.
- Each token has an ordered list of groups; the first one with the attribute wins. For example `danger` reads `PopupError`, then `DiagnosticError`.
- A diff token a theme leaves out falls back to the meaning colour (`ok`, `danger`, `warn`, `info`).
- `row.hl`, `cell_hl` and styled text name a token, not a group. An unknown token is refused with the allowed list.
- The window follows the active theme and updates on `ColorScheme`.
- Contrast is guarded: see [colours and contrast](colours-and-contrast.md).
- `:OpenTUI theme dump` prints the resolved tokens as JSON.

## Examples

```lua value
local dump = vim.json.decode(require("opentui.theme").dump())
local names = vim.tbl_keys(dump.tokens)
table.sort(names)
return { tokens = #names, has_danger = dump.tokens.danger ~= nil, min_contrast = dump.min_contrast }
```

```output
{
  has_danger = true,
  min_contrast = 4.5,
  tokens = 22
}
```

```lua value
local ui = require("opentui.ui")
local ok, err = pcall(ui.list, { id = "x", sections = { { id = "s", rows = { { id = "a", label = "a", hl = "PopupError" } } } } })
return err
```

```output
sections[1].rows[1].hl: unknown token "PopupError" (a highlight group name is not allowed here; use one of danger, warn, ok, info, dim, key, desc, mode, title, section, bullet, match, label, fg)
```

## Errors

- `sections[1].rows[1].hl: unknown token "PopupError" (a highlight group name is not allowed here; use one of danger, warn, ok, ...)`.

## Feature flag

- None.
