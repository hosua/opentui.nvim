# messages
<!-- type: concept -->
Message takeover draws Neovim's messages and command line with popup.nvim floats. It is off by default.

## Fields

- Turn it on with `setup({ messages = { enabled = true } })` or `:OpenTUI messages on`. Off: `:OpenTUI messages off`. State: `:OpenTUI messages status`.
- It uses `vim.ui_attach` with `ext_messages`. Neovim 0.12.6 is the tested version; `:checkhealth opentui` warns on any other.
- Options: `messages.set_cmdheight` (true lets Neovim set `cmdheight` to 0 while attached) and `messages.timeout_ms` (a one-line message and a warn toast stay this long; 0 keeps a one-line message until cleared).
- Errors (`emsg`, `echoerr`, `lua_error`, `rpc_error`, `vim.notify` ERROR) open a modal anchored to the bottom. Any key closes it and is still acted on; `⏎` and `␣` only close it.
- Warnings become a toast. Ordinary messages use one line at the bottom. Several lines, long text and listings use a bordered float. Text that does not fit goes to a pager (`j/k`, `C-d/C-u`, `gg/G`, `/`, `q/Esc`).
- `:messages` opens a `ui.list` with search.
- The command line, the mode, `showcmd` and the ruler are drawn too.
- Built-in prompts (`:confirm`, `:s///c`, `input()`, `inputlist()`) are shown in a float that never takes focus. Neovim still reads the answer keys.
- Safety: the callback and every draw run under `pcall`. The first error detaches, the built-in messages return and the lost message is echoed again.
- It never attaches headless, inside VS Code, or beside Neovim's built-in `ui2` or noice.nvim.

## Examples

```lua value
-- headless: nothing attaches, and the status says why
local messages = require("opentui.messages")
local attached = messages.enable()
return { attached = attached, status = messages.status() }
```

```output
{
  attached = false,
  status = "off: no UI is attached (headless): messages keep going to stdout"
}
```

```lua value
local messages = require("opentui.messages")
messages.disable()
return messages.status()
```

```output
off: no UI is attached (headless): messages keep going to stdout
```

## Errors

- `:OpenTUI messages` with another word: `usage: :OpenTUI messages on|off|status`.
- A refused attach warns `opentui: messages stay off: <reason>` and leaves the built-in messages alone.

## Feature flag

- None. The takeover is a config switch, off until turned on.
