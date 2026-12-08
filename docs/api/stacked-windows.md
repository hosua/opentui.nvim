# stacked windows
<!-- type: concept -->
A window opened with `parent` is drawn inside the process of an open OpenTUI window instead of in a process of its own.

## Fields

- Every OpenTUI window is one `opentui-nvim` process, about 90-110 MB of RSS each. A palette, a menu or a confirm over a big screen used to cost a second one. A stacked window costs a few MB: its own session on the same socket, no float and no job.
- `parent = handle` stacks the window on the window `handle` stands for. `parent = true` stacks it on the OpenTUI window that has the cursor. The handle of a stacked window stands for the window it is drawn in, so windows over a stacked window pile up in the same process.
- The parent's process draws the window over itself, with its own border, title and key legend, centred, never bigger than the parent (the parent's border excluded). It is at least as wide as its legend when the parent allows.
- The keys go to the stacked window while it is open, and back to the parent when it ends. Closing it (`h:close()`, `q`, `Esc`, a choice) leaves the parent open with the cursor in it.
- Closing the parent closes every window stacked on it at once. Their `on_close` hears `"parent"`.
- Not stacked, and opened as a window of their own as before: no parent given, the parent is not mounted yet or is closing, the parent is an app (`ui.app`), the binary predates stacking, or the window has `modal = false` or a `position`. `ui.app` windows are never stacked.
- Only the plugin knows whether a window is a question about its parent. Open the window first and close the parent later only when the window should go with the parent; a window that must outlive its parent is opened without `parent`.
- A stacked window is clamped to the parent: a long confirm over a small list is cut to the list's size. Size the parent for what goes on it.
- `ui.features.child_windows` is true when this copy knows `parent`.

## Examples

```lua value
-- a plugin opts in where a window is a sub-window of its own screen
local ui = require("opentui.ui")
local screen = ui.list({ id = "docs.stack.screen", sections = { { id = "s", title = "S", rows = { { id = "a", label = "a" } } } } })
local palette = ui.list({
  id = "docs.stack.palette",
  parent = screen,
  sections = { { id = "p", title = "P", rows = { { id = "x", label = "x" } } } },
})
return { screen = screen:is_open(), palette = palette:is_open() }
```

```output
{
  palette = true,
  screen = true
}
```

```lua value
return require("opentui.ui").features.child_windows
```

```output
true
```

## Errors

- `parent: expected true, false or a window handle, got string`: `parent` is neither a boolean nor a handle.

## Feature flag

- `ui.features.child_windows`.
