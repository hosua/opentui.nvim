# app.useApp
<!-- type: library -->
`useApp()` returns the app's context: the args from Lua, the theme, the size, and the functions to talk to Neovim.

## Fields

- `args`: the object from `ui.app{ args }` (`{}` when none).
- `size`, `theme`, `title`, `focused` (false while a dialog or another window has the keyboard), `busy`, `bus`, `rpc`.
- `call(handler, payload, timeoutMs)`: a request. Lua answers with the handler's return value, or the promise rejects with Lua's error. Standalone it always rejects.
- `setTitle(text, { danger })`: retitle the float; `danger` draws it in the danger colour until the next call.
- `resize(width, height)`: asks for another inner size; resolves to what Lua granted (at least 28x6).
- `log(level, message)`: a line for `:OpenTUI log`. Levels: `debug`, `info`, `warn`, `error`.
- `close(reason)`: ends the window.

## Examples

```tsx frame size=44x6 keys=t
import { AppWindow, useApp, useAppKeys } from "opentui-nvim/app";

export default function main() {
  const app = useApp();
  const legend = useAppKeys([{ key: "t", desc: "retitle", run: () => app.setTitle("Renamed") }]);
  return <AppWindow legend={legend}>{() => <text>press t</text>}</AppWindow>;
}
```

```output
╭──────────────── Renamed ─────────────────╮
│press t                                   │
│                                          │
│                                          │
│                                          │
╰─────────── t retitle  q close ───────────╯
```

```tsx frame size=44x6 keys=c,wait
import { useState } from "react";
import { AppWindow, useApp, useAppKeys } from "opentui-nvim/app";

export default function main() {
  const app = useApp();
  const [reply, setReply] = useState("(none)");
  const legend = useAppKeys([
    { key: "c", desc: "call", run: () => app.call("greet").then((r) => setReply(String(r))).catch((e: Error) => setReply(e.message)) },
  ]);
  return <AppWindow legend={legend}>{() => <text>{`reply: ${reply}`}</text>}</AppWindow>;
}
```

```output
╭──────────────────────────────────────────╮
│reply: not running inside Neovim ($NVIM is│
│not set)                                  │
│                                          │
│                                          │
╰──────────── c call  q close ─────────────╯
```

## Errors

- `useApp()` throws outside an app host. `useOptionalApp()` returns null there.
- `call` rejects with `not running inside Neovim` when standalone, with Lua's message when a handler is unknown or throws, and after the timeout.

## Feature flag

- `ui.features.app`
