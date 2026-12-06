# handle.idle
<!-- type: handle -->
`h:idle()` clears the status [h:busy](handle.busy.md) set.

## Fields

- No arguments.
- Does nothing when no status is showing, and in the popup fallback.

## Examples

```lua frame size=44x7
local h = require("opentui.ui").list({
  id = "docs.idle.frame",
  title = "Branches",
  sections = { { id = "b", title = "Remote", rows = { { id = "m", label = "origin/main" } } } },
})
h:busy("Fetching…")
h:set_rows("b", { { id = "m", label = "origin/main" }, { id = "d", label = "origin/dev" } })
h:idle()
```

```output
╭──────────────── Branches ────────────────╮
│▾ Remote  (2)                             │
│  • origin/main                           │
│  • origin/dev                            │
│                                          │
│                                          │
╰───── j/k move  J/K header  q close ──────╯
```

```lua value
local h = require("opentui.ui").list({ id = "docs.idle", sections = { { id = "s", title = "S", rows = { { id = "a", label = "a" } } } } })
h:busy("Fetching…")
h:idle()
return h:is_open()
```

```output
true
```

```lua value
local h = require("opentui.ui").list({ id = "docs.idle2", sections = { { id = "s", title = "S", rows = { { id = "a", label = "a" } } } } })
h:idle()
return "no status was showing; nothing happened"
```

```output
no status was showing; nothing happened
```

## Errors

- None.

## Feature flag

- None.
