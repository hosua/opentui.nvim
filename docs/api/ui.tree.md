# ui.tree
<!-- type: function -->
`ui.tree(spec)` shows nested rows. `l` and `h` open and close a branch; `J` and `K` jump between top-level nodes.

## Fields

- `id` (required), `title`, `rows`: nodes `{ id, label, hint, hl, marked, disabled, data, children, lazy, expanded }`.
- `expanded = true` starts a branch open. `⏎` folds a branch and selects a leaf.
- `lazy = true`: the node is filled by `on_expand(node, cb)`. It shows a loading row until `cb(children)`, `cb(nil, message)` or 5 s.
- `on_expand(node, cb)`: `cb(children)` fills the node; `cb(nil, "message")` shows the error under it.
- `intro`, `empty`, `multi`, `search`, `keys`, `on_select`, `on_action`, `on_marks`, `preview`, `esc`, `select_desc`: as in [ui.list](ui.list.md).
- `parent` (`true` or a handle): draw the window inside the process of an open window instead of in a process of its own, see [stacked windows](stacked-windows.md). `ui.features.child_windows`.

## Examples

```lua frame size=44x8
require("opentui.ui").tree({
  id = "docs.tree",
  title = "Files",
  rows = {
    { id = "src", label = "src", expanded = true, children = {
      { id = "src/a.lua", label = "a.lua", hint = "M" },
      { id = "src/b.lua", label = "b.lua" },
    } },
    { id = "docs", label = "docs", children = { { id = "docs/x.md", label = "x.md" } } },
  },
  on_select = function(node) end,
})
```

```output
╭───────────────── Files ──────────────────╮
│  ▾ src                                   │
│      a.lua  M                            │
│      b.lua                               │
│  ▸ docs                                  │
│                                          │
│                                          │
╰─────── j/k move  ⏎ open  q close ────────╯
```

```lua frame size=44x6 keys=return,wait
require("opentui.ui").tree({
  id = "docs.lazy",
  title = "Lazy",
  rows = { { id = "vendor", label = "vendor", lazy = true }, { id = "src", label = "src", children = {} } },
  on_expand = function(node, cb) cb({ { id = "v1", label = "dep" } }) end,
})
```

```output
╭────────────────── Lazy ──────────────────╮
│  ▾ vendor                                │
│      dep                                 │
│  ▸ src                                   │
│                                          │
╰─────── j/k move  ⏎ open  q close ────────╯
```

```lua value
local ok, err = pcall(require("opentui.ui").tree, { id = "t", rows = { { id = "a", label = "a", lazy = true } } })
return err
```

```output
rows[1].lazy: needs `on_expand` on the tree
```

## Errors

- A lazy node needs an `on_expand`: ``rows[1].lazy: needs `on_expand` on the tree``.
- Node ids are unique across all levels.
- The other errors of [ui.list](ui.list.md) apply.

## Feature flag

- `ui.features.preview_pane`, `ui.features.search`, `ui.features.multi`, `ui.features.range_marks` (`V` starts a visual range, `␣` or `V` marks it: as in [ui.list](ui.list.md)).
