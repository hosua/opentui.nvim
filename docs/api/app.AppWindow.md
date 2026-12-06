# app.AppWindow
<!-- type: library -->
`AppWindow` from `opentui-nvim/app` is the window around an app's body: theme, the key legend, the busy line, the too-small screen, and its own border outside Neovim.

## Fields

- `legend` (required): the legend of the current mode. `useAppKeys` returns it.
- `min`: the smallest `{ w, h }` worth drawing. Default 28x6; below it the window says `window too small`.
- `children(inner)`: a function that gets the inner size `{ w, h }` and returns the body.
- Inside Neovim the float's border carries the title and the legend. Standalone, `AppWindow` draws them.
- While Lua has called `h:busy(text)` the body gets one row less and the text shows above the bottom border.

## Examples

```tsx frame size=40x7
import { AppWindow, useAppKeys } from "opentui-nvim/app";

export default function main() {
  const legend = useAppKeys([{ key: "r", desc: "refresh", run: () => {} }]);
  return (
    <AppWindow legend={legend}>
      {(inner) => <text>{`inner size ${inner.w}x${inner.h}`}</text>}
    </AppWindow>
  );
}
```

```output
╭──────────────────────────────────────╮
│inner size 38x5                       │
│                                      │
│                                      │
│                                      │
│                                      │
╰───────── r refresh  q close ─────────╯
```

```tsx frame size=24x4
import { AppWindow, useAppKeys } from "opentui-nvim/app";

export default function main() {
  const legend = useAppKeys([]);
  return <AppWindow legend={legend}>{() => <text>hidden</text>}</AppWindow>;
}
```

```output
window too small: 24x4,
needs 28x6
```

## Errors

- Outside an app host, `useApp()` inside it throws `useApp() must run inside an app loaded by opentui-nvim app`.
- A `legend` that is not a list throws while drawing; the window shows the error in red.

## Feature flag

- `ui.features.app`
