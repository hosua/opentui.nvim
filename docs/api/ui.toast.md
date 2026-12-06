# ui.toast
<!-- type: function -->
`ui.toast(lines, opts)` shows a message that goes by on its own. It is a Lua float: no process starts.

## Fields

- `lines`: a string or a list of strings.
- `opts.level`: `"plain"`, `"info"`, `"warn"`, `"danger"`, `"ok"` (or `"error"`). See [levels](levels.md).
- `opts.timeout_ms`: milliseconds before it closes, or `false` to stay until dismissed.
- `opts.position`: `"center"`, `"top_right"` or `"bottom_right"`. Toasts in a corner stack.
- `opts.dismiss_on`: an event `{ event, pattern }`, a list of them, or a function polled every `poll_ms`. See [ui.notice](ui.notice.md).
- `opts.close_on_activity = false`: only the timeout closes it.
- `opts.on_close(reason)`: once, when it is gone. The reason is `"event"`, `"timeout"`, `"quit"` or `"error"`.
- `opts.focusable`, `opts.keys`, `opts.on_action`: a toast that takes the cursor and keys.
- Returns `{ win, close, is_open }`.

## Examples

```lua value
local h = require("opentui.ui").toast({ "Saved 3 files." }, { level = "ok" })
local lines = vim.api.nvim_buf_get_lines(vim.api.nvim_win_get_buf(h.win), 0, -1, false)
return lines
```

```output
{ "", "  Saved 3 files.  ", "" }
```

```lua value
local h = require("opentui.ui").toast("Formatting…", { timeout_ms = 4000, position = "top_right" })
local was_open = h.is_open()
h.close()
return { was_open = was_open, is_open_after_close = h.is_open() }
```

```output
{
  is_open_after_close = false,
  was_open = true
}
```

```lua value
local ok, err = pcall(require("opentui.ui").toast, { "x" }, { level = "loud" })
return err
```

```output
opts.level: expected "plain", "info", "warn", "danger", "ok" or "error", got "loud"
```

## Errors

- `opts.level: expected "plain", "info", "warn", "danger", "ok" or "error", got "loud"`.
- `opts.timeout_ms: expected a number > 0 or false`.
- `opts.keys: keys need focusable = true`.
- An unknown option is `opts.name: unknown field`.

## Feature flag

- `ui.features.toast_top_right`, `ui.features.toast_close_on_activity`, `ui.features.dismiss_on`, `ui.features.levels`.
