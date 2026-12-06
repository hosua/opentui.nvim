# handle.busy
<!-- type: handle -->
`h:busy(text)` shows a one-line loading status above the bottom border while a job runs. [h:idle()](handle.idle.md) clears it.

## Fields

- `text`: a string.
- The status takes one row of the body. In an app, `useApp().busy` holds it and `AppWindow` draws it.
- In the popup fallback it is an `info` notification.

## Examples

```lua frame size=44x7
local h = require("opentui.ui").list({
  id = "docs.busy.frame",
  title = "Branches",
  sections = { { id = "b", title = "Remote", rows = "loading" } },
})
h:busy("Fetching…")
```

```output
╭──────────────── Branches ────────────────╮
│▾ Remote  (…)                             │
│    Loading…                              │
│                                          │
│                                          │
│  Fetching…                               │
╰───── j/k move  J/K header  q close ──────╯
```

```lua value
local h = require("opentui.ui").list({ id = "docs.busy", sections = { { id = "s", title = "S", rows = { { id = "a", label = "a" } } } } })
h:busy("Fetching…")
return h:is_open()
```

```output
true
```

```lua value
local h = require("opentui.ui").list({ id = "docs.busy2", sections = { { id = "s", title = "S", rows = { { id = "a", label = "a" } } } } })
local ok, err = pcall(h.busy, h, 42)
return err
```

```output
busy: expected a string, got number
```

## Errors

- `busy: expected a string, got number`.

## Feature flag

- None.
