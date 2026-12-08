# ui.tabs
<!-- type: function -->
`ui.tabs(spec)` shows lists, tables and trees as tabs. `1`-`9`, `[` and `]` switch. Each tab keeps its cursor, folds, marks and sort.

## Fields

- `id` (required), `title`, `tabs`: a list of `{ id, title, spec }`, at most 9.
  - The kind of a tab is `kind`, or it follows from `sections` (list), `columns` (table), `rows` (tree), `fields` (form).
  - A tab id cannot contain a dot.
- `active`: the id of the tab to start on.
- `on_tab(id)`: the user switched tabs.
- `keys`, `on_action`: for the whole window. Every tab's legend shows them; a tab's own key on the same key wins. A press runs the window's `on_action(action, ctx)` with `ctx.tab`.
- `search`, `esc`, `preview`: as in [ui.list](ui.list.md).
- The legend is the active tab's plus `1-N tab` and `[/] prev/next tab`.
- `h:add_tab(tab)` and `h:remove_tab(id)` change the tabs while the window is open.
- `parent` (`true` or a handle): draw the window inside the process of an open window instead of in a process of its own, see [stacked windows](stacked-windows.md). `ui.features.child_windows`.

## Examples

```lua frame size=50x9
require("opentui.ui").tabs({
  id = "docs.tabs",
  title = "Session manager",
  tabs = {
    { id = "s", title = "Sessions", spec = { sections = { { id = "a", title = "Saved", rows = {
      { id = "one", label = "work" }, { id = "two", label = "play" },
    } } } } },
    { id = "p", title = "Processes", spec = {
      columns = { { id = "name", title = "name", fill = true }, { id = "mem", title = "memory", align = "right" } },
      rows = { { id = "n", cells = { name = "nvim", mem = "912 MB" } } },
    } },
  },
})
```

```output
╭─────────────── Session manager ────────────────╮
│ 1 Sessions  2 Processes                        │
│────────────────────────────────────────────────│
│▾ Saved  (2)                                    │
│  • work                                        │
│  • play                                        │
│                                                │
│                                                │
╰──── j/k move  J/K header  1-2 tab  q close ────╯
```

```lua frame size=50x9 keys=2
require("opentui.ui").tabs({
  id = "docs.tabs2",
  title = "Second tab",
  tabs = {
    { id = "a", title = "List", spec = { sections = { { id = "x", title = "X", rows = { { id = "r", label = "row" } } } } } },
    { id = "b", title = "Tree", spec = { rows = { { id = "d", label = "dir", expanded = true, children = { { id = "f", label = "file" } } } } } },
  },
})
```

```output
╭────────────────── Second tab ──────────────────╮
│ 1 List  2 Tree                                 │
│────────────────────────────────────────────────│
│  ▾ dir                                         │
│      file                                      │
│                                                │
│                                                │
│                                                │
╰────── j/k move  ⏎ open  1-2 tab  q close ──────╯
```

```lua value
local ok, err = pcall(require("opentui.ui").tabs, { id = "t", tabs = { { id = "a.b", title = "x", spec = { rows = {} } } } })
return err
```

```output
tabs[1].id: a tab id cannot contain a dot (patches address a tab as tabs.<id>.…)
```

## Errors

- A tab id with a dot is refused with its path, `tabs[1].id`.
- More than 9 tabs, a duplicate tab id and a tab without a kind are refused.
- `h:remove_tab` cannot remove the last tab.

## Feature flag

- `ui.features.tabs_dynamic`, `ui.features.form_tab`, `ui.features.keys_all`.
