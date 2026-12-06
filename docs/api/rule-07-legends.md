# rule 07 legends
<!-- type: concept -->
Rule 07 (design/docs/07-ui-guidelines.md) says the key legend is the only place keys are listed, and it lists every key that does something and nothing that does nothing.

## Fields

- The legend is one line in the bottom border, `key desc` pairs two spaces apart. [legend](legend.md) can move it to the top or hide it.
- The window is at least as wide as its legend, capped at the screen. An explicit `width` wins: the legend is trimmed instead.
- When trimmed, entries drop by `priority`, highest first. `q close` never drops.
- The legend comes from the same table that binds the keys (see [keys](keys.md)), so the two cannot drift.
- Keys are icons: `⏎` Enter, `␣` Space, `⇥` Tab, `⌫` Backspace, `⇧⏎` Shift+Enter. Other keys stay text: `j/k`, `Esc`, `C-x`.
- Every list-like window binds the standard keys. A plugin adds actions and does not rebind them.
- Exceptions: digits are vim counts in a list, table and tree, and `zR` on a lazy tree opens only what is loaded.
- A key that is bound but should not show is `hidden = true` in an app, for aliases only.
- `esc = "close"` makes Esc close a transient picker; the legend then reads `q/Esc close`.

## Examples

```lua frame size=80x7
require("opentui.ui").list({
  id = "docs.rule07",
  title = "Wide enough",
  multi = true,
  search = true,
  keys = { { key = "t", desc = "tag", action = "tag", priority = 2 }, { key = "d", desc = "delete", action = "delete", priority = 3 } },
  sections = { { id = "s", title = "Rows", rows = { { id = "a", label = "a" } } } },
  on_action = function() end,
})
```

```output
╭──────────────────────────────── Wide enough ─────────────────────────────────╮
│▾ Rows  (1)                                                                   │
│    a                                                                         │
│                                                                              │
│                                                                              │
│                                                                              │
╰────── j/k move  J/K header  ␣ mark  / search  t tag  d delete  q close ──────╯
```

```lua frame size=34x7
require("opentui.ui").list({
  id = "docs.rule07.narrow",
  title = "Trimmed",
  multi = true,
  search = true,
  keys = { { key = "t", desc = "tag", action = "tag", priority = 2 }, { key = "d", desc = "delete", action = "delete", priority = 3 } },
  sections = { { id = "s", title = "Rows", rows = { { id = "a", label = "a" } } } },
  on_action = function() end,
})
```

```output
╭─────────── Trimmed ────────────╮
│▾ Rows  (1)                     │
│    a                           │
│                                │
│                                │
│                                │
╰── j/k move  ␣ mark  q close ───╯
```

```lua frame size=40x6
require("opentui.ui").list({
  id = "docs.rule07.esc",
  title = "Transient picker",
  esc = "close",
  sections = { { id = "s", title = "Rows", rows = { { id = "a", label = "a" } } } },
})
```

```output
╭────────── Transient picker ──────────╮
│▾ Rows  (1)                           │
│  • a                                 │
│                                      │
│                                      │
╰─ j/k move  J/K header  q/Esc close ──╯
```

## Errors

- A key on a standard navigation key is refused: `keys[1].key: "j" is a standard navigation key and cannot be rebound`.
- A key that does nothing is not listed. A plugin cannot list a key without binding it, because the legend is built from the binding table.

## Feature flag

- `ui.features.esc`, `ui.features.select_desc`, `ui.features.explicit_width`, `ui.features.legend_config`.
