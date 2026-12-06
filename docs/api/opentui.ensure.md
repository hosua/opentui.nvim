# opentui.ensure
<!-- type: function -->
`require("opentui").ensure(cb)` makes sure a fresh binary exists, building it when needed, then calls `cb(ok)`.

## Fields

- `cb(ok)`: `true` when a binary can run, `false` when it cannot.
- A fresh binary calls `cb(true)` at once.
- A stale or missing binary is built (needs bun) when `auto_build` is true and `bin` is not set.
- With `auto_build = false`, or a custom `bin`, a stale binary still works and `cb(true)` runs. A missing one shows `opentui: <why>. Run :OpenTUI build` and calls `cb(false)`.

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
local ok
require("opentui").ensure(function(result) ok = result end)
return ok
```

```output
false
```

## Errors

- A failed build calls `cb(false)` after saying why.

## Feature flag

- None.
