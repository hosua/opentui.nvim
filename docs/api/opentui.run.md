# opentui.run
<!-- type: function -->
`require("opentui").run(args, opts)` runs a command that draws no window (`html2md`, `modules`, `version`) and returns its output.

## Fields

- `args`: a list from [opentui.argv](opentui.argv.md).
- `opts.stdin`: text for the command's stdin. `opts.timeout`: milliseconds, default 30000.
- `opts.on_done(stdout, err)`: with it, `run` returns at once and calls this later.
- Without `on_done` it blocks and returns `stdout, nil`, or `nil, err`.
- A missing binary returns `nil, "the binary <path> is missing (run :OpenTUI build)"`.

## Examples

```lua value
local opentui = require("opentui")
local md, err = opentui.run(opentui.argv("html2md"), { stdin = "<h1>Title</h1><p>Some <b>bold</b> text.</p>" })
return { md = md, err = err }
```

```output
{
  md = "# Title\n\nSome **bold** text."
}
```

```lua value
local opentui = require("opentui")
local out, err = opentui.run(opentui.argv("html2md", { file = "/no/such/page.html" }))
return { out = out, err = err }
```

```output
{
  err = "opentui-nvim: cannot read /no/such/page.html: ENOENT: no such file or directory, open '/no/such/page.html'"
}
```

## Errors

- A command that exits non-zero returns `nil` and its stderr.
- A command that runs past the timeout returns `nil` and the error text.

## Feature flag

- None.
