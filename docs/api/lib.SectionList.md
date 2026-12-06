# lib.SectionList
<!-- type: library -->
`SectionList` is the list window body as an app component. It takes the wire form of a [ui.list](ui.list.md) spec (`kind = "list"`).

## Fields

- `spec` (required): `{ kind = "list", id, sections, intro, keys, search, multi, ... }`.
- `size` (required): the inner size from `AppWindow`.
- `onEffect(effect, state)`: every effect the list asks for: an event for Lua, or `{ type: "quit" }`.
- `onLegend(items)`: the legend of the current mode.
- `apiRef`: gets the dispatcher once, so the app can feed patches in.
- `active = false` hands the keyboard to something on top.

## Examples

```tsx frame size=44x9
import { AppWindow } from "opentui-nvim/app";
import { SectionList } from "opentui-nvim/ui";
import { useState } from "react";

const spec = {
  kind: "list" as const,
  id: "targets",
  sections: [{ id: "t", title: "Targets", rows: [{ id: "wt", label: "working tree", hint: "3 changed" }, { id: "m", label: "origin/main" }] }],
};

export default function main() {
  const [legend, setLegend] = useState([]);
  return <AppWindow legend={legend}>{(inner) => <SectionList spec={spec} size={inner} onEffect={() => {}} onLegend={setLegend} />}</AppWindow>;
}
```

```output
╭──────────────────────────────────────────╮
│▾ Targets  (2)                            │
│  • working tree  3 changed               │
│  • origin/main                           │
│                                          │
│                                          │
│                                          │
│                                          │
╰────── j/k move  ⏎ select  q close ───────╯
```

```tsx frame size=44x9 keys=j,space
import { AppWindow } from "opentui-nvim/app";
import { SectionList } from "opentui-nvim/ui";
import { useState } from "react";

const spec = {
  kind: "list" as const,
  id: "marks",
  multi: true,
  sections: [{ id: "f", title: "Files", rows: [{ id: "a", label: "a.lua" }, { id: "b", label: "b.lua" }] }],
};

export default function main() {
  const [legend, setLegend] = useState([]);
  return <AppWindow legend={legend}>{(inner) => <SectionList spec={spec} size={inner} onEffect={() => {}} onLegend={setLegend} />}</AppWindow>;
}
```

```output
╭──────────────────────────────────────────╮
│▾ Files  (2)                              │
│  ● a.lua                                 │
│    b.lua                                 │
│                                          │
│                                          │
│                                          │
│                                          │
╰── j/k move  ⏎ select  ␣ mark  q close ───╯
```

## Errors

- A section without `rows` and `groups` is not drawn.
- The Lua side validates a spec with field paths; this component trusts the wire form it is given.

## Feature flag

- `ui.features.app_mdview` (the app components shipped together).
