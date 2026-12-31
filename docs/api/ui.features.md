# ui.features
<!-- type: function -->
`require("opentui.ui").features` is a read-only table of booleans: what this copy of opentui.nvim can do. A plugin reads it instead of setting a field and catching `unknown field`.

## Fields

- `ui.features.<name>`: true when the field or function exists and works. An unknown name is `false`.
- Windows: `list`, `table`, `tree`, `tabs`, `preview`, `confirm`, `input`, `form`, `app`, `toast`, `notice`.
- List fields: `esc`, `start`, `search`, `search_filter`, `multi`, `groups`, `select_desc`, `preview_pane`.
- Dialogs: `levels`, `confirm_sync`, `confirm_yn`, `keys_all`, `dismiss_on`.
- Apps: `app_emit`, `app_script_emit`, `app_position`, `app_full`, `app_modal`, `app_danger_title`, `app_mdview`, `app_mdreader`, `mdreader_link_targets`, `mdview_active`, `mdview_render_block`, `mdview_search_highlight`, `mdview_headings`.
- Core: `ensure_why`.
- Wave G: `table_search_filter`, `range_marks`, `filter_no_matches`.
- Handle: `marks_read`, `on_marks`, `tabs_dynamic`.
- `require("opentui.features").list()` returns every flag with its value.
- A flag that is false is a field the design names that is not built yet; setting it raises `unknown field`.
- The table is a read-only proxy: assigning to it raises, and `pairs` does not list it.

## Examples

```lua value
local ui = require("opentui.ui")
return { esc = ui.features.esc, app = ui.features.app, not_a_flag = ui.features.not_a_flag }
```

```output
{
  app = true,
  esc = true,
  not_a_flag = false
}
```

```lua value
local list = require("opentui.features").list()
return { has_esc = list.esc, count_is_positive = vim.tbl_count(list) > 20 }
```

```output
{
  count_is_positive = true,
  has_esc = true
}
```

```lua value
local ui = require("opentui.ui")
local spec = { id = "docs.features", sections = { { id = "s", title = "S", rows = { { id = "a", label = "a" } } } } }
if ui.features.esc then
  spec.esc = "close"
end
return spec.esc
```

```output
close
```

## Errors

- Assigning to the table raises.
- A name that is not a flag reads as `false`; there is no error.

## Feature flag

- This page is the flag list. `ui.features.levels` is the first one to check for levels.
