# lib.usePublishLegend
<!-- type: library -->
`usePublishLegend(items)` keeps the Neovim float's footer legend in step with `items`. Call it with the keys of the current mode.

## Fields

- `items`: a list of `{ key, desc }`, or `[key, desc]` pairs.
- It publishes again whenever the content changes.
- Lua reads the lines from the file in `$OPENTUI_NVIM_LEGEND` and the footer follows within about 150 ms. The last valid line wins.
- `publishLegend(items)` does the same once, from anywhere.
- Outside a Neovim float both do nothing. An app that publishes needs no legend of its own inside the window.

## Examples

```tsx frame size=40x5
import { usePublishLegend } from "opentui-nvim";

export default function main() {
  usePublishLegend([{ key: "j/k", desc: "move" }, { key: "esc", desc: "back" }]);
  return <text>legend published</text>;
}
```

```output
legend published
```

```tsx frame size=40x5 keys=m
import { useState } from "react";
import { useKeyboard } from "@opentui/react";
import { usePublishLegend } from "opentui-nvim";

export default function main() {
  const [mode, setMode] = useState("normal");
  usePublishLegend(mode === "normal" ? [{ key: "m", desc: "mode" }] : [{ key: "esc", desc: "back" }]);
  useKeyboard((e) => {
    if (e.name === "m") setMode("insert");
  });
  return <text>{`mode: ${mode}`}</text>;
}
```

```output
mode: insert
```

## Errors

- Nothing throws. A line that is not valid JSON is ignored by Lua.

## Feature flag

- None.
