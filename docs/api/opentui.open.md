# opentui.open
<!-- type: function -->
`require("opentui").open(args, opts)` runs a UI command in a floating terminal. It builds the binary first when needed.

**Deprecated, use `ui.app`.** The first call in a session shows one `vim.deprecate` notice. It stays until the callers listed in DECISIONS.md move to `ui.app`.

## Fields

- `args`: a list from [opentui.argv](opentui.argv.md).
- `opts.title`: the float's title. Default `opentui <command>`.
- `opts.legend`: a list of `{ key, desc }` pairs for the border. Default: the command's own (`md view` has one).
- `opts.env`: environment variables. `opts.width`, `opts.height`: a share of the editor (at most 1) or cells.
- `opts.on_exit(code)`: called when the command ends. A non-zero code also shows `opentui: <command> exited with code N`.
- The `md` command gets `--no-legend`, because its legend is in the border.
- A float needs a UI. The examples put a stand-in where the terminal float goes, to show what `open` hands it.

## Examples

```lua value
local seen
require("opentui.term").open = function(o) seen = o end -- the stand-in for the terminal float
local opentui = require("opentui")
opentui.open(opentui.argv("md", { file = "notes.md" }), { title = "Notes" })
return { args = seen.args, title = seen.title, has_legend = seen.legend ~= nil }
```

```output
{
  args = { "md", "--file=notes.md", "--no-legend" },
  has_legend = true,
  title = "Notes"
}
```

```lua value
local seen
require("opentui.term").open = function(o) seen = o end
local opentui = require("opentui")
opentui.open({ "run", "app.tsx" }, { title = "App", legend = { { "q", "close" } }, width = 0.5 })
return { args = seen.args, legend = seen.legend, width = seen.width }
```

```output
{
  args = { "run", "app.tsx" },
  legend = { { "q", "close" } },
  width = 0.5
}
```

## Errors

- When the binary cannot be built, nothing opens and the build says why.
- A command that exits with an error shows `opentui: ... exited with code N`.

## Feature flag

- None.
