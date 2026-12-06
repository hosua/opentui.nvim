# app.useAppKeys
<!-- type: library -->
`useAppKeys(keys, opts)` binds a key table and returns the legend for it. The keys and the legend come from one table, so they cannot drift.

## Fields

- `keys`: a list of `{ key, desc, run, priority, hidden }`.
  - `key` is a name as `keyName` writes it: `j`, `space`, `return`, `C-d`, `escape`.
  - `priority`: higher drops first when the window is narrow. Default 1.
  - `hidden`: bound but not in the legend. For aliases only.
- `opts.esc = true`: `Esc` closes like `q`, and the legend reads `q/Esc`.
- `q` closes the window and never drops from the legend.
- Keys are inert while the window is not focused.
- Returns the legend, to give to [app.AppWindow](app.AppWindow.md).

## Examples

```tsx frame size=44x6
import { AppWindow, useAppKeys } from "opentui-nvim/app";

export default function main() {
  const legend = useAppKeys([
    { key: "o", desc: "open", run: () => {} },
    { key: "d", desc: "delete", run: () => {}, priority: 2 },
  ]);
  return <AppWindow legend={legend}>{() => <text>two keys</text>}</AppWindow>;
}
```

```output
╭──────────────────────────────────────────╮
│two keys                                  │
│                                          │
│                                          │
│                                          │
╰─────── o open  d delete  q close ────────╯
```

```tsx frame size=44x6 keys=n
import { useState } from "react";
import { AppWindow, useAppKeys } from "opentui-nvim/app";

export default function main() {
  const [n, setN] = useState(0);
  const legend = useAppKeys([{ key: "n", desc: "next", run: () => setN(n + 1) }], { esc: true });
  return <AppWindow legend={legend}>{() => <text>{`count ${n}`}</text>}</AppWindow>;
}
```

```output
╭──────────────────────────────────────────╮
│count 1                                   │
│                                          │
│                                          │
│                                          │
╰────────── n next  q/Esc close ───────────╯
```

## Errors

- Nothing throws. A key name that `keyName` never produces is bound but never fires.
- Two entries on the same key: the first one runs.

## Feature flag

- `ui.features.app`
