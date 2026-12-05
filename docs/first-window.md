# Write your first window and your first app

Two ways to put a window on screen. Start with a spec; reach for an app only when no spec fits.

- **A spec** (`ui.list`, `ui.table`, `ui.confirm`, …) is a Lua table. No TypeScript. Lua owns the data and the actions; the shared host draws it.
- **An app** (`ui.app`) is a `.tsx` file your plugin ships. It uses the same widgets, theme and legend, and calls the Lua functions you name.

Both open in a `popup.nvim` float with the title in the top border and the key legend in the bottom border. You never draw those.

## 1. A window from a spec

```lua
local ui = require("opentui.ui")

local function branch_rows()
  local names = vim.fn.systemlist({ "git", "branch", "--format=%(refname:short)" })
  return vim.tbl_map(function(name)
    return { id = name, label = name }
  end, names)
end

local h = ui.list({
  id = "my.menu",                       -- one window per id: opening it again refocuses
  title = "Pick a branch",
  search = true,                        -- /, n, N
  sections = {
    { id = "local", title = "Local", rows = branch_rows() },
  },
  keys = { { key = "d", desc = "delete", action = "delete", danger = true } },  -- danger asks first
  on_select = function(row, ctx)
    vim.fn.system({ "git", "switch", row.id })
    ctx.handle:close("select")
  end,
  on_action = function(action, ctx)
    if action == "delete" then
      vim.fn.system({ "git", "branch", "-D", ctx.row.id })
      ctx.handle:set_rows("local", branch_rows())   -- later, when the data changes: replace one section's rows
    end
  end,
})
h:busy("Fetching…")                     -- a loading line above the border while a job runs
h:idle()
```

- Every row has a stable `id`. Callbacks get the row back with its opaque `data`; `data` never leaves Lua.
- The legend is generated from the same `keys` table that binds them. Do not list keys anywhere else.
- A bad spec raises before anything opens, with the path of the field: `sections[1].rows[2].id: expected non-empty string`.
- Without the binary the same spec opens through `popup.list_menu` (content parity, not the layout).
- Try the others with `:OpenTUI demo confirm|input|form|table|tree|tabs|preview`.

Ask before you rely on a field a newer copy has:

```lua
local ui = require("opentui.ui")
local spec = { id = "my.pick", title = "Pick", sections = { { id = "a", title = "A", rows = { { id = "x", label = "x" } } } } }
if ui.features.esc then spec.esc = "close" end      -- transient picker: Esc closes
ui.list(spec)
```

## 2. A confirm and a message

```lua
local ui = require("opentui.ui")

local key = ui.confirm.sync({
  title = "Discard changes", danger = true,
  lines = { "lua/mappings.lua", "This cannot be undone." },
  choices = { { key = "y", label = "discard" }, { key = "n", label = "keep", default = true } },
})
if key == "y" then discard() end
ui.toast({ "discarded" }, { level = "ok" })
```

`confirm.sync` works from a mapping and answers keys while it waits (`C-c` does nothing; `q` and `Esc` cancel, returning nil). With no UI attached (headless, a script) it does not wait: it returns the key of the choice marked `default`. Prefer `on_choice` when nothing has to wait for the answer.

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
    { key: "g", desc: "greet", run: () => void app.call("greet", { name: args.name }).then((r) => setReply(String(r))).catch((e: Error) => setReply(`error: ${e.message}`)) },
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
local ui = require("opentui.ui")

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
- Catch what `app.call` rejects with (as the sample does): a promise nobody catches is a crash, and a crashing app ends its window with `on_close("error")` and a notice with the last lines.
- An app has no popup fallback. Check `ui.features.app` and offer another route (a spec, a terminal tool) when the binary is missing.

The example that ships with the plugin is `ts/examples/hello-app/app.tsx` (open it with `:OpenTUI demo app`); its Lua side is `lua/opentui/demo.lua`.

### A page viewer, a tree and a list inside an app

`MdView`, `Tree` and `SectionList` come from `opentui-nvim` and draw inside an `AppWindow`:

```tsx
import { AppWindow, MdView, useApp, type PriorityItem } from "opentui-nvim";

function Viewer({ pages }: { pages: Record<string, string> }) {
  const app = useApp();
  const [at, setAt] = useState("index.md");
  const [legend, setLegend] = useState<PriorityItem[]>([]);
  return (
    <AppWindow legend={legend}>
      {(inner) => (
        <MdView content={pages[at] ?? "# Not found"} title={at} legend={false} truecolor header={false}
          size={inner} onQuit={() => app.close("quit")} onLegend={setLegend}
          onLink={(link) => setAt(link.href)} />   // Tab picks a link, ⏎ follows it
      )}
    </AppWindow>
  );
}
```

Add `history={{ canBack, canForward, onBack, onForward }}` for `H`/`L`, and `keys={[…]}` for your own keys: both end up in the legend by themselves. A complete page viewer with history is `tests/live/fixtures/mdview_app.tsx`. Inside an app `MdView` uses the theme's colours.

## 4. Test it

- Pure logic and reducers: `bun test`. A screen: `testRender` from `@opentui/react/test-utils` with a scripted `Rpc` (see `ts/test/ui_app.test.tsx`).
- Without a terminal: `opentui-nvim app hello.tsx --args='{"name":"Ann"}' --script keys.json --frames out/` writes a text frame per `{ "frame": "name" }` step. `keys.json` is a JSON array of steps: `{"key":"g"}`, `{"keys":["j","j"]}`, `{"wait":"idle"}`, `{"resize":[60,20]}`, `{"click":[x,y]}`, `{"frame":"after-greet"}`. Key names are a printable character or `C-d`, `S-down`, `return`, `escape`, `tab`, `space`, `up`, `down`, `left`, `right`, `backspace`. `out/effects.json` says how the window ended. In this driver there is no Neovim, so `app.call` rejects.
- The Lua side: the fake host in `tests/fake_host.lua` replays `hello`, `call` and `closing` through the real `opentui.rpc.dispatch` without a process.
- Typecheck and lint in your plugin through `scripts/tui-test.mk` (see the README, "Developing a plugin").
