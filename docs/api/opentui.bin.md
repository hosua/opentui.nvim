# opentui.bin
<!-- type: function -->
`require("opentui").bin()` returns the path of the compiled binary.

## Fields

- No arguments. Returns a string.
- The path is `bin` from [setup](opentui.setup.md) when set, else `<plugin>/bin/opentui-nvim`.
- It does not check that the file exists: use `vim.fn.executable(...)`, or [opentui.ensure](opentui.ensure.md).

## Examples

```lua value
return vim.fn.fnamemodify(require("opentui").bin(), ":t")
```

```output
opentui-nvim
```

```lua value
require("opentui").setup({ bin = "/opt/tools/opentui-nvim" })
return require("opentui").bin()
```

```output
/opt/tools/opentui-nvim
```

## Errors

- None.

## Feature flag

- None.
