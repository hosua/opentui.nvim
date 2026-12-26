# ui.app
<!-- type: function -->
`ui.app(spec)` opens your own screen: a `.tsx` file the shared host loads. Lua keeps the data and the actions and exposes only the handlers it names. An app has no popup fallback: without the binary the window does not open, says why, and `on_close("error")` runs.

## Fields

- `id` (required), `title`, `entry` (required): the path of a `.ts` or `.tsx` file. Its default export (or `main`) is a function of the args object and returns the screen.
- `args`: one JSON object the app reads with `useApp().args`. Not argv.
- `handlers`: `{ name = function(payload, ctx) end }`, the only Lua functions the app can call. A handler returns JSON data; a handler that throws is logged and returned to the app as an error.
- `on_close(reason)`: `"quit"`, `"replaced"` or `"error"`.
- `width`, `height` (a centred window), `keys`, `on_action`, `renderer`.
- `position`: `"center"` (the default), `"right"`, `"left"`, `"bottom"` or `"full"`. A window at an edge fills the editor along it. `size` is its width (right, left) or height (bottom): cells, or a share of the editor when it is 1 or less (default 0.4 of the width, 0.3 of the height). It never goes below 28x6 or past the screen, and follows the editor when it is resized. A window at an edge is sized by `size`; `width` and `height` are refused, and `size` is refused when centred. The app's own size request changes the size along the same axis.
- `position = "full"`: the whole editor except one free cell on every side. It takes no `size`, `width` or `height`. Unless `modal = false`, it also keeps the cursor: a click beside it or `<C-w>w` comes straight back. Dialogs and notices above it still work.
- `modal`: `false` opens the window without taking the cursor. The editor stays usable and the app is told it has no keyboard, so it ignores keys until it is focused. Focus it with `h:focus()`, `:OpenTUI focus [id]` ([ui.focus](ui.focus.md)), `focus_key` or `<C-w>w`, which also puts it back in terminal mode. `h:blur()` gives the cursor back ([handle.blur](handle.blur.md)). Opening the same spec again does not take the cursor either.
- `focus_key`: a normal-mode key such as `"<C-w>m"` that focuses the window, mapped while it is open and removed when it closes. Only with `modal = false`.
- The handle adds `h:emit(name, payload)` and `h:set_title(text, { danger })`; `h:busy(text)` shows the loading line.
- Run an app standalone with `opentui-nvim app app.tsx --args='{"target":"HEAD"}'`. See [app.AppWindow](app.AppWindow.md) and [app.useApp](app.useApp.md).

## Examples

```lua value
local entry = vim.fn.tempname() .. ".tsx"
vim.fn.writefile({ "export default function main() { return null }" }, entry)
local h = require("opentui.ui").app({
  id = "docs.app",
  title = "Diff",
  entry = entry,
  args = { target = "HEAD" },
  handlers = { open_file = function(p) return { ok = true } end },
  on_close = function(reason) end,
})
return { kind = h.norm.kind, title = h.norm.title, args = h.norm.args, is_open = h:is_open() }
```

```output
{
  args = {
    target = "HEAD"
  },
  is_open = true,
  kind = "app",
  title = "Diff"
}
```

```lua value
local entry = vim.fn.tempname() .. ".tsx"
vim.fn.writefile({ "export default function main() { return null }" }, entry)
local norm = require("opentui.app").normalize({
  id = "docs.side", entry = entry, position = "right", size = 0.4, modal = false, focus_key = "<C-w>m",
})
-- where the float goes on a 120x40 editor
local env = { columns = 120, lines = 40, cmdheight = 1, laststatus = 3, showtabline = 0, tabpages = 1 }
return { position = norm.position, modal = norm.modal, rect = require("opentui.placement").rect(norm.position, norm.size, env) }
```

```output
{
  modal = false,
  position = "right",
  rect = {
    col = 70,
    height = 36,
    row = 0,
    width = 48
  }
}
```

```tsx frame size=40x8
import { AppWindow, useApp, useAppKeys } from "opentui-nvim/app";

export default function main() {
  const app = useApp();
  const legend = useAppKeys([{ key: "o", desc: "open", run: () => {} }]);
  return (
    <AppWindow legend={legend}>
      {() => <text>{`window ${app.size.w}x${app.size.h}`}</text>}
    </AppWindow>
  );
}
```

```output
╭──────────────────────────────────────╮
│window 40x8                           │
│                                      │
│                                      │
│                                      │
│                                      │
│                                      │
╰────────── o open  q close ───────────╯
```

```lua value
local ui = require("opentui.ui")
local ok, err = pcall(ui.app, { id = "x", entry = "/no/such/file.tsx" })
return err
```

```output
spec.entry: cannot read /no/such/file.tsx
```

## Errors

- `spec.entry: cannot read /no/such/file.tsx` when the file is missing.
- `spec.id: expected non-empty string`, `spec.args: expected a table of named values`, `spec.handlers.name: expected function`.
- `spec.args` that holds a function or a cycle is refused with its path.
- An unknown handler name called by the app is refused; the window stays open. Requests time out after 5 s.
- `h:emit` on another kind of window raises.

## Feature flag

- `ui.features.app`, `ui.features.app_emit`, `ui.features.app_script_emit`, `ui.features.app_position`, `ui.features.app_full`, `ui.features.app_modal`, `ui.features.app_danger_title`, `ui.features.app_mdview`.
