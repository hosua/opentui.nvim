# Write your first window and your first app

Two ways to put a window on screen. Start with a spec; reach for an app only when no spec fits.

- **A spec** (`ui.list`, `ui.table`, `ui.confirm`, …) is a Lua table. No TypeScript. Lua owns the data and the actions; the shared host draws it.
- **An app** (`ui.app`) is a `.tsx` file your plugin ships. It uses the same widgets, theme and legend, and calls the Lua functions you name.

Both open in a `popup.nvim` float with the title in the top border and the key legend in the bottom border. You never draw those.

## 1. A window from a spec

```lua
local ui = require("opentui.ui")

local h = ui.list({
  id = "my.menu",                       -- one window per id: opening it again refocuses
  title = "Pick a branch",
  search = true,                        -- /, n, N
  sections = {
    { id = "local", title = "Local", rows = {
      { id = "main", label = "main", hint = "2 ahead" },
      { id = "dev", label = "dev", hl = "warn", hint = "diverged" },
    } },
  },
  keys = { { key = "d", desc = "delete", action = "delete", danger = true } },  -- danger asks first
  on_select = function(row, ctx) vim.cmd("Git switch " .. row.id) end,
  on_action = function(action, ctx) if action == "delete" then delete(ctx.row.id) end end,
})
h:set_rows("local", fresh_rows)         -- later: replace one section's rows
h:busy("Fetching…"); h:idle()
```

- Every row has a stable `id`. Callbacks get the row back with its opaque `data`; `data` never leaves Lua.
- The legend is generated from the same `keys` table that binds them. Do not list keys anywhere else.
- A bad spec raises before anything opens, with the path of the field: `sections[1].rows[2].id: expected non-empty string`.
- Without the binary the same spec opens through `popup.list_menu` (content parity, not the layout).
- Try the others with `:OpenTUI demo confirm|input|form|table|tree|tabs|preview`.

Ask before you rely on a field a newer copy has:

```lua
if ui.features.esc then spec.esc = "close" end      -- transient picker: Esc closes
```

## 2. A confirm and a message

```lua
local key = ui.confirm.sync({
  title = "Discard changes", danger = true,
  lines = { "lua/mappings.lua", "This cannot be undone." },
  choices = { { key = "y", label = "discard" }, { key = "n", label = "keep", default = true } },
})
if key == "y" then discard() end
ui.toast({ "discarded" }, { level = "ok" })
```

`confirm.sync` works from a mapping. Prefer `on_choice` when nothing has to wait for the answer.

## 3. An app

Make `opentui/hello.tsx` in your plugin:

```tsx
import { AppWindow, useApp, useAppEvent, useAppKeys } from "opentui-nvim/app";
import { Line } from "opentui-nvim/ui";
import { fit } from "opentui-nvim/rows";
import { useState } from "react";

function Hello({ args }: { args: { name: string } }) {
  const app = useApp();
  const [reply, setReply] = useState("");
  const [ping, setPing] = useState(0);
  useAppEvent("ping", () => setPing((n) => n + 1));          // h:emit("ping") from Lua
  const legend = useAppKeys([
    { key: "g", desc: "greet", run: () => void app.call("greet", { name: args.name }).then((r) => setReply(String(r))) },
  ]);
  const t = app.theme.tokens;
  return (
    <AppWindow legend={legend}>
      {(inner) => <Line tc={app.theme.truecolor} row={fit([{ t: ` ${reply || "press g"}  pings: ${ping}`, fg: t.fg }], inner.w)} />}
    </AppWindow>
  );
}

export default function main(args: { name: string }) {
  return <Hello args={args} />;
}
```

And open it from Lua:

```lua
local h = ui.app({
  id = "my.hello",
  title = "Hello",
  entry = vim.fn.stdpath("config") .. "/opentui/hello.tsx",
  args = { name = "Ann" },                                  -- the app's one JSON object
  handlers = { greet = function(p) return "hello, " .. p.name end },
})
h:emit("ping")
```

How it works:

- `args` arrive as the function's argument. `handlers` are the only Lua functions the app can call, by name. Anything else is refused and logged.
- `useApp()` gives `call`, `setTitle`, `resize`, `log`, `close`, plus `theme`, `focused` and `busy`. `useAppEvent(name, fn)` hears `h:emit(name, payload)`.
- `useAppKeys` binds the table and publishes the legend; `q` closes and never drops from a narrow legend.
- `app.resize(w, h)` asks for another size and Lua clamps it to the screen. `app.log("info", "…")` writes to the log file; read it with `:OpenTUI log`.
- Everything the app imports comes from the binary: `@opentui/*`, `react`, `opentui-nvim` and its subpaths. Your plugin needs no `node_modules` to run it.
- An app has no popup fallback. Check `ui.features.app` and offer another route (a spec, a terminal tool) when the binary is missing.

The example that ships with the plugin is `ts/examples/hello-app/app.tsx` (open it with `:OpenTUI demo app`); its Lua side is `lua/opentui/demo.lua`.

## 4. Test it

- Pure logic and reducers: `bun test`. A screen: `testRender` from `@opentui/react/test-utils` with a scripted `Rpc` (see `ts/test/ui_app.test.tsx`).
- Without a terminal: `opentui-nvim app hello.tsx --args='{"name":"Ann"}' --script keys.json --frames out/` writes a text frame per `{ "frame": "name" }` step.
- The Lua side: the fake host in `tests/fake_host.lua` replays `hello`, `call` and `closing` through the real `opentui.rpc.dispatch` without a process.
- Typecheck and lint in your plugin through `scripts/tui-test.mk` (see the README, "Developing a plugin").
