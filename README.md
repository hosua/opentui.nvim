# opentui.nvim

Shared OpenTUI base: a compiled host binary, a shared TS lib and a Lua launcher

## Install

Private repo: lazy.nvim loads the local checkout, and only clones from
GitHub (which needs `gh auth setup-git`) when the checkout is missing.

```lua
-- lua/configs/lazy.lua
dev = { path = "~/dev", fallback = true },

-- lua/plugins/opentui.lua
return { { "hosua/opentui.nvim", dev = true, cmd = { "OpenTUI" }, opts = {} } }
```

## Commands

| Command | What it does |
|---|---|

## Default keymaps

None are installed unless `keymaps = true`. Suggested:

| Key | Command |
|---|---|

## Configuration

Every option, with its default:

```lua
require("opentui").setup {
  notify = true,
}
```

## Health

`:checkhealth opentui`

## Development

```bash
make test         # headless unit tests, no dependencies
make integration  # against a throwaway XDG tree
make check        # stylua --check
```
