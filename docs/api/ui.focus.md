# ui.focus
<!-- type: function -->
`ui.focus(id)` moves the cursor into an open window and back into terminal mode. It is what `:OpenTUI focus [id]` calls. It is for an app opened with `modal = false`, which opens without the cursor.

## Fields

- `id`: the window's id, as given to `ui.app { id = … }`. Any open window answers.
- Without `id`: the latest app that was opened with `modal = false` and is still open.
- Returns `true`, or `false, why` when there is nothing to focus. It never raises.
- The window is entered the way `h:focus()` enters it. An app that is not focused ignores its keys, so this is also how the keyboard goes back to it.

## Examples

```lua value
local ui = require("opentui.ui")
return { ui.focus("docs.no_such_window") }
```

```output
{ false, 'no open window "docs.no_such_window"' }
```

```lua value
local ui = require("opentui.ui")
return { ui.focus() }
```

```output
{ false, "no window to focus (an app opened with modal = false is not open)" }
```

## Errors

- `no open window "<id>"` for an id that is not open.
- `no window to focus (an app opened with modal = false is not open)` when no id is given and no such app is open. `:OpenTUI focus` shows these as a warning.

## Feature flag

- `ui.features.app_modal`
