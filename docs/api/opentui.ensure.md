# opentui.ensure
<!-- type: function -->
`require("opentui").ensure(cb)` makes sure a fresh binary exists, building it when needed, then calls `cb(ok, why)`.

## Fields

- `cb(ok, why)`: `ok` is `true` when a binary can run, `false` when it cannot. `why` is a string when there is something to say, else `nil`.
- A fresh binary calls `cb(true)` at once, with no `why`.
- A binary that cannot run calls `cb(false, why)`: the reason, or the build output when the build failed. A plugin shows `why` instead of looking the reason up itself.
- A stale or missing binary is built (needs bun) when `auto_build` is true and `bin` is not set.
- With `auto_build = false`, or a custom `bin`, a stale binary still works: `cb(true, why)` with `why` saying it is stale. A missing one shows `opentui: <why>. Run :OpenTUI build` and calls `cb(false, "<why>. Run :OpenTUI build")`.

## Examples

```lua value
local ok
require("opentui").ensure(function(result) ok = result end)
return ok
```

```output
true
```

```lua value
require("opentui").setup({ bin = "/no/such/opentui-nvim", auto_build = false })
local ok, why
require("opentui").ensure(function(result, reason) ok, why = result, reason end)
return { ok = ok, why = why }
```

```output
{
  ok = false,
  why = "the binary /no/such/opentui-nvim does not exist. Run :OpenTUI build"
}
```

## Errors

- A failed build calls `cb(false, output)` after saying why; without bun, `why` says so.

## Feature flag

- `ui.features.ensure_why`
