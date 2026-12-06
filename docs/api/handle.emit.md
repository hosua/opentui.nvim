# handle.emit
<!-- type: handle -->
`h:emit(name, payload)` sends an event to a `ui.app` window. The app hears it with [useAppEvent](app.useAppEvent.md).

## Fields

- `name`: a non-empty string.
- `payload`: JSON data: strings, numbers, booleans, lists and tables with string keys. No functions or cycles.
- Returns true when the event was sent or queued, false when the window is not open.
- Before the app has drawn its first frame the events wait and are sent in order.
- Only an app hears events.

## Examples

```lua value
local entry = vim.fn.tempname() .. ".tsx"
vim.fn.writefile({ "export default function main() { return null }" }, entry)
local h = require("opentui.ui").app({ id = "docs.emit", entry = entry })
return h:emit("files", { count = 3 })
```

```output
true
```

```lua value
local entry = vim.fn.tempname() .. ".tsx"
vim.fn.writefile({ "export default function main() { return null }" }, entry)
local h = require("opentui.ui").app({ id = "docs.emit2", entry = entry })
local ok, err = pcall(h.emit, h, "files", { callback = function() end })
return err
```

```output
emit: payload.callback: a function cannot be sent to the app
```

## Errors

- `emit: only a ui.app window hears events (this one is a list)`.
- `emit: the event name must be a non-empty string, got ...`.
- `emit: payload.callback: a function cannot be sent to the app`.

## Feature flag

- `ui.features.app_emit`
