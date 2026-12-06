# lib.Tree
<!-- type: library -->
`Tree` is a tree window body as an app component. It takes the same spec as [ui.tree](ui.tree.md), in its wire form: no functions, `kind = "tree"`.

## Fields

- `spec` (required): `{ kind = "tree", id, title, rows, keys, search, multi, ... }`. `has_on_select = true` lists `⏎ select`.
- `size` (required): the inner size from `AppWindow`.
- `onEffect(effect)`: an event for Lua (`{ type: "event", event: { action, ... } }`), or `{ type: "quit" }`.
- `onLegend(items)`: the legend of the current mode.
- `apiRef`, `active`, `debounce`: as for `Widget`.

## Examples

```tsx frame size=44x9
import { AppWindow } from "opentui-nvim/app";
import { Tree } from "opentui-nvim/tree";
import { useState } from "react";

const spec = {
  kind: "tree" as const,
  id: "files",
  rows: [
    { id: "src", label: "src", expanded: true, children: [{ id: "src/a.ts", label: "a.ts", hint: "M" }] },
    { id: "README.md", label: "README.md" },
  ],
};

export default function main() {
  const [legend, setLegend] = useState([]);
  return <AppWindow legend={legend}>{(inner) => <Tree spec={spec} size={inner} onEffect={() => {}} onLegend={setLegend} />}</AppWindow>;
}
```

```output
╭──────────────────────────────────────────╮
│  ▾ src                                   │
│      a.ts     M                          │
│    README.md                             │
│                                          │
│                                          │
│                                          │
│                                          │
╰─────── j/k move  ⏎ open  q close ────────╯
```

```tsx frame size=44x9 keys=j,return
import { AppWindow } from "opentui-nvim/app";
import { Tree } from "opentui-nvim/tree";
import { useState } from "react";

const spec = {
  kind: "tree" as const,
  id: "files",
  rows: [
    { id: "src", label: "src", children: [{ id: "src/a.ts", label: "a.ts" }] },
    { id: "docs", label: "docs", children: [{ id: "docs/x.md", label: "x.md" }] },
  ],
};

export default function main() {
  const [legend, setLegend] = useState([]);
  return <AppWindow legend={legend}>{(inner) => <Tree spec={spec} size={inner} onEffect={() => {}} onLegend={setLegend} />}</AppWindow>;
}
```

```output
╭──────────────────────────────────────────╮
│  ▸ src                                   │
│  ▾ docs                                  │
│      x.md                                │
│                                          │
│                                          │
│                                          │
│                                          │
╰─────── j/k move  ⏎ open  q close ────────╯
```

## Errors

- A spec that is not a tree spec draws nothing useful; `kind` must be `"tree"`.
- A lazy node needs the app to answer: patch its children in with the host's `apiRef`.

## Feature flag

- `ui.features.app_mdview` (the app components shipped together).
