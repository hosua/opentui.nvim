# lib.useListNav
<!-- type: library -->
`useListNav(ctx, onAction, active)` gives a list the vim keys: `j k gg G`, counts, `C-d C-u C-f C-b`, `/ n N`, `⏎` and `q`.

## Fields

- `ctx`: `{ total, page, matches(query) }`. `total` is the row count, `page` the rows in view, `matches` the row indices for a query.
- `onAction(action, nav)`: `"quit"` or `"select"`.
- `active = false` stops it reading keys, for when a popup has the keyboard.
- Returns `{ nav, set }`. `nav.cursor` is the row index.
- Nothing else is handled: no arrows, PageUp, PageDown, Home or End.

## Examples

```tsx frame size=30x6 keys=j,j
import { useListNav } from "opentui-nvim";

const rows = ["alpha", "beta", "gamma", "delta"];

export default function main() {
  const { nav } = useListNav({ total: rows.length, page: 4, matches: (q) => rows.flatMap((r, i) => (r.includes(q) ? [i] : [])) });
  return (
    <box flexDirection="column">
      {rows.map((r, i) => (
        <text key={r}>{`${i === nav.cursor ? ">" : " "} ${r}`}</text>
      ))}
    </box>
  );
}
```

```output
  alpha
  beta
> gamma
  delta
```

```tsx frame size=30x6 keys=G
import { useListNav } from "opentui-nvim";

const rows = ["alpha", "beta", "gamma", "delta"];

export default function main() {
  const { nav } = useListNav({ total: rows.length, page: 4, matches: () => [] });
  return (
    <box flexDirection="column">
      {rows.map((r, i) => (
        <text key={r}>{`${i === nav.cursor ? ">" : " "} ${r}`}</text>
      ))}
    </box>
  );
}
```

```output
  alpha
  beta
  gamma
> delta
```

## Errors

- Nothing throws. A search with no match sets `nav.notFound`.

## Feature flag

- None.
