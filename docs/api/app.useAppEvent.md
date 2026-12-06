# app.useAppEvent
<!-- type: library -->
`useAppEvent(name, fn)` hears the event Lua sends with `h:emit(name, payload)`. The latest `fn` is always the one called.

## Fields

- `name`: the event name, a non-empty string.
- `fn(payload)`: gets the JSON payload.
- Events sent before the first frame wait and arrive in order.
- `useApp().bus.fire(name, payload)` fires the same event inside the app. In a test script, `{"emit": name, "payload": ...}` sends it the way `h:emit` does (the examples here use `keys=emit:name=json`).

## Examples

```tsx frame size=40x6
import { useState } from "react";
import { AppWindow, useAppEvent, useAppKeys } from "opentui-nvim/app";

export default function main() {
  const [last, setLast] = useState("nothing yet");
  useAppEvent<{ count: number }>("files", (p) => setLast(`${p.count} files`));
  const legend = useAppKeys([]);
  return <AppWindow legend={legend}>{() => <text>{`heard: ${last}`}</text>}</AppWindow>;
}
```

```output
╭──────────────────────────────────────╮
│heard: nothing yet                    │
│                                      │
│                                      │
│                                      │
╰────────────── q close ───────────────╯
```

```tsx frame size=40x6 keys=emit:files={"count":3}
import { useState } from "react";
import { AppWindow, useAppEvent, useAppKeys } from "opentui-nvim/app";

export default function main() {
  const [last, setLast] = useState("nothing yet");
  useAppEvent<{ count: number }>("files", (p) => setLast(`${p.count} files`));
  const legend = useAppKeys([]);
  return <AppWindow legend={legend}>{() => <text>{`heard: ${last}`}</text>}</AppWindow>;
}
```

```output
╭──────────────────────────────────────╮
│heard: 3 files                        │
│                                      │
│                                      │
│                                      │
╰────────────── q close ───────────────╯
```

## Errors

- Outside an app host the hook throws, as `useApp` does.
- In Lua, `h:emit` raises `emit: only a ui.app window hears events` on another kind of window, and `emit: the event name must be a non-empty string` for a bad name.

## Feature flag

- `ui.features.app_emit`
