# commands.settings
<!-- type: command -->
`:OpenTUI settings` opens the [settings window](settings-window.md): the eight [rules](opentui.rules.md) as a form. `:OpenTUI settings reset` deletes the saved file, so `setup()` and the house style apply again.

## Fields

- `:OpenTUI settings`: opens the form. A change applies at once and is saved as it is made; there is no Save button.
- `:OpenTUI settings reset`: removes `stdpath("state")/opentui/settings.json` and redraws with the rules from `setup()`.
- Only a rule that differs from `setup()` and the house style is written to the file. Setting a rule back to what `setup()` says removes it from the file.
- `<Tab>` completes `reset`. Any other word is an error.
- `require("opentui.settings").get()` returns the rules in effect; `.set(id, value)` and `.reset()` do what the window and `reset` do.

## Examples

```lua value
local settings = require("opentui.settings")
local spec = require("opentui.settings_ui").spec()
spec.on_change("icons", false)
spec.on_change("legend_position", "top")
local fh = assert(io.open(settings.path(), "r"))
local text = fh:read("*a")
fh:close()
settings.reset()
return vim.json.decode(text)
```

```output
{
  icons = false,
  legend_position = "top"
}
```

```lua value
local settings = require("opentui.settings")
settings.set("contrast_guard", false)
local saved = vim.uv.fs_stat(settings.path()) ~= nil
require("opentui.commands").dispatch({ "settings", "reset" }, false)
return { saved_before = saved, saved_after = vim.uv.fs_stat(settings.path()) ~= nil, contrast_guard = settings.rule("contrast_guard") }
```

```output
{
  contrast_guard = true,
  saved_after = false,
  saved_before = true
}
```

```lua value
local seen = {}
local notify = vim.notify
vim.notify = function(msg) seen[#seen + 1] = msg end
require("opentui.commands").dispatch({ "settings", "wipe" }, false)
vim.notify = notify
return seen
```

```output
{ "opentui: usage: :OpenTUI settings [reset]" }
```

```lua value
return require("opentui.commands").complete("r", "OpenTUI settings r", 0)
```

```output
{ "reset" }
```

## Errors

- `opentui: usage: :OpenTUI settings [reset]` for any other second word.
- A save that fails (a read-only state directory) warns once, `could not save the settings to <path>: <why>`; the change still applies for this session.
- A saved file that is not a JSON object is ignored with a warning; a field in it with an unknown name or a wrong type is dropped and the rest is kept. `reset` removes the file.

## Feature flag

- None.
