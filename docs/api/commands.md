# commands
<!-- type: command -->
`:OpenTUI <sub> [args]` is the one user command. Every subcommand completes with `<Tab>`.

## Fields

- `:OpenTUI build`: build `bin/opentui-nvim` now (needs bun).
- `:OpenTUI modules`: import every bundled package and report ok or fail.
- `:OpenTUI md {file}`: view a markdown file in a float.
- `:OpenTUI demo [confirm|input|form|tabs|table|tree|preview|app] [popup]`: a window declared from Lua. `popup` forces the fallback.
- `:OpenTUI focus [id]`: move the cursor into an app opened with `modal = false`: the latest, or the one with `id`. See [ui.focus](ui.focus.md).
- `:OpenTUI log`: the tail of the log apps write to (`stdpath("state")/opentui.log`). `q` closes.
- `:OpenTUI theme dump`: print the colour tokens windows are drawn with, as JSON.
- `:OpenTUI messages [on|off|status]`: see [messages](messages.md).
- `:OpenTUI settings [reset]`: the eight rules in a form, saved as you change them; `reset` deletes the saved file. See [commands.settings](commands.settings.md).
- An unknown subcommand lists the ones that exist.

## Examples

```lua value
local commands = require("opentui.commands")
local names = vim.tbl_keys(commands.subcommands)
table.sort(names)
return names
```

```output
{ "build", "demo", "focus", "log", "md", "messages", "modules", "settings", "theme" }
```

```lua value
local commands = require("opentui.commands")
return commands.complete("th", "OpenTUI th", 0)
```

```output
{ "theme" }
```

```lua value
local commands = require("opentui.commands")
return commands.args.demo
```

```output
{ "confirm", "input", "form", "tabs", "table", "tree", "preview", "app", "popup" }
```

## Errors

- `opentui: unknown subcommand "x" (have: build, demo, ...)`.
- `:OpenTUI md` with no file: `opentui: :OpenTUI md needs a file`; an unreadable file: `opentui: cannot read <path>`.
- `:OpenTUI theme` without `dump`: `usage: :OpenTUI theme dump`.

## Feature flag

- None.
