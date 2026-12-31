--- `require("opentui.ui").features`: what this copy of opentui.nvim can do, as plain booleans, so a
--- plugin can feature-detect instead of probing the validator (which raises on an unknown field):
---
---   local ui = require "opentui.ui"
---   if ui.features.esc then spec.esc = "close" end
---   if ui.features.app then ui.app { … } else fallback() end
---
--- A flag is true when the field or function exists and works in this copy. A flag that is false
--- is a field the design names (03-lua-api.md) that is not built yet; setting it raises
--- "unknown field". `tests/spec/features_spec.lua` checks every flag against the validators, so a
--- flag cannot drift from the code.
local M = {}

--- Static flags, grouped as the docs name them.
M.table = {
  -- windows: `ui.<name>` exists
  list = true,
  table = true,
  tree = true,
  tabs = true,
  form_tab = true, -- a tab whose spec has `fields`: a form as a tab body (on_change, on_submit)
  preview = true,
  confirm = true,
  input = true,
  form = true,
  app = true,
  toast = true,
  notice = true,

  -- fields of list, table, tree and tabs
  intro = true, -- list: a foldable help section
  columns = true, -- list: one or two columns
  multi = true, -- list: marks with ␣
  search = true, -- `/`, `n`, `N`
  search_filter = true, -- search = "filter": `/` narrows the list as you type, with a query line and a match count
  start = true, -- list: the row the cursor begins on
  esc = true, -- esc = "close"
  groups = true, -- section.groups: titled runs of rows inside a section (stops, folds, one block)
  subtitle = true, -- section.subtitle: `▾ Title (N)  ·  subtitle` with section_style = "inline"
  section_style = true, -- "inline": keymap-helper's headers, blocks and spacing
  intro_title = true,
  intro_collapsed = true,
  intro_segs = true, -- styled intro lines that wrap at their separators
  row_columns = true, -- mode padded, one shared key column capped at lhs_max
  label_min = true, -- columns = "auto" keeps this much of a label before falling to one column
  max_width = true, -- the window is sized to its content up to this many cells per column
  close_restores_focus = true, -- h:close() returns the cursor to the window the list was opened from, at once
  select_desc = true, -- list, table, tree: the word for ⏎ in the legend; no `⏎ select` when there is no on_select
  modal = true,
  size = true, -- width and height
  explicit_width = true, -- a spec `width` is kept: the legend is trimmed to it, the window does not widen
  renderer = true, -- "auto" | "opentui" | "popup"
  preview_pane = true, -- preview = { position, size, on_preview } on a list, table or tree
  on_expand = true, -- tree: lazy nodes
  sort = true, -- table: `s`
  table_fill = true, -- table: a column with fill = true takes the width the others leave
  preview_title = true, -- the pane is titled with the row's label, not its id
  preview_yields = true, -- the pane gives way when the list would shrink below its content (56 cells at most)
  search_reveal = true, -- / n N jump into folded sections and open them
  legend_select_desc = true, -- no `⏎ select` in the legend where ⏎ does nothing
  confirm_key_case = true, -- ui.confirm rows show Y/N as written
  danger_hue = true, -- the contrast guard keeps a danger title red; dim and disabled rows reach 4.5:1

  -- keys = { { key, desc, action, … } }
  key_priority = true,
  key_danger = true, -- the key asks first
  key_confirm = true, -- confirm = false skips it
  key_marks = true, -- a danger key's confirm names every marked row (marks = false: only the cursor row)
  key_when = false, -- when = "<row kind>": not built

  -- dialogs
  confirm_sync = true, -- ui.confirm.sync: redraws and answers keys while it waits
  confirm_danger = true,
  input_secret = true,
  input_validate = true,
  input_complete = true,
  form_number = true,
  form_choice = true,
  form_toggle = true,

  -- messages
  toast_top_right = true, -- ui.toast position "top_right"
  toast_stack = true, -- toasts in a corner stack instead of overlapping
  toast_on_close = true,
  notice_wait = true,
  notice_on_close = true,

  -- core additions: the plan's steps 1-3
  dismiss_on = true, -- ui.toast, ui.notice: timeout_ms = false, dismiss_on (events or a predicate), poll_ms, focusable; on_close(reason) says "event"
  levels = true, -- level = "plain" | "info" | "warn" | "danger" (and "ok", "error" = "danger") on ui.notice, ui.toast, ui.confirm; glyphs from config `icons`
  confirm_yn = true, -- ui.confirm.yn and ui.confirm.ync
  keys_all = true, -- the `keys` table on every modal kind: notice and toast (focusable), confirm, input, form, app
  rules = true, -- setup({ rules = { legend_position, icons, contrast_guard, danger_confirm, centered_title, meaning_colors, error_modal, dialog_takeover } })
  settings_window = true, -- :OpenTUI settings and :OpenTUI settings reset; the saved file stdpath("state")/opentui/settings.json
  legend_config = true, -- setup({ legend = { position, separator, icons } }), read by the Lua floats and sent to the TUI in `mount`

  -- apps
  app_handlers = true,
  app_emit = true, -- h:emit(name, payload)
  app_resize = true, -- the app may ask for a size
  app_danger_title = true, -- h:set_title(text, { danger = true }), and an app's setTitle(text, { danger })
  app_log = true, -- the app's log lines and :OpenTUI log
  app_mdview = true, -- "opentui-nvim": MdView (onLink, keys, history, onLegend), syntaxStyle, extractLinks
  mdview_active = true, -- MdView { active }: false binds no keys and lists none
  mdview_render_block = true, -- MdView { renderBlock(block, ctx) }
  mdview_search_highlight = true, -- a committed search colours its matches with the `match` token
  mdview_headings = true, -- MdViewApi headings() and scrollToHeading(), and MdView { viewRef }
  app_mdreader = true, -- "opentui-nvim": MdReader, a markdown page with a cursor, its own search, links and a jump list
  mdreader_link_targets = true, -- MdReader { linkTargets = false }: a link shows its label only
  app_tree = true, -- "opentui-nvim": Tree, the tree window body as an app component
  app_section_list = true, -- "opentui-nvim": SectionList and Widget as app components

  -- core requests, wave F
  ensure_why = true, -- opentui.ensure(cb): cb(ok, why)
  app_position = true, -- ui.app { position = "center"|"right"|"left"|"bottom", size }
  app_full = true, -- ui.app { position = "full" }: the whole editor but a margin of one cell; a modal one keeps the focus
  app_modal = true, -- ui.app { modal = false, focus_key }: no cursor on open; h:blur(), ui.focus(id), :OpenTUI focus
  app_script_emit = true, -- `opentui-nvim app --script`: the step { emit = name, payload = … } plays h:emit

  -- tables
  table_cell_hl = true, -- row.cell_hl = { [column id] = meaning }: one cell in its own colour
  table_tree = true, -- row.children / row.expanded: rows that fold, siblings sorted inside their parent
  table_reverse = true, -- `S` reverses the sort (or the plugin's own order)
  table_intro = true, -- ui.table { intro = { lines } } above the header; patchable
  empty_patch = true, -- h:update { empty = "text" } on a table or tree (false: the default text)
  marks_read = true, -- h:marks(): the marked ids now
  on_marks = true, -- on_marks(marked, ctx) when the user marks or unmarks a row

  table_search_filter = true, -- ui.table { search = "filter" }: `/` narrows the rows as you type (query line, "N of M", "No matches")
  range_marks = true, -- list, table, tree with multi: `V` starts a visual range, moving extends it, ␣ or `V` marks it
  filter_no_matches = true, -- a filter that leaves nothing shows a "No matches" line (list, table)

  -- the handle
  busy = true, -- h:busy / h:idle
  select = true, -- h:select(id)
  select_tab = true,
  tabs_dynamic = true, -- h:add_tab(tab), h:remove_tab(id) on an open tabs window
  focus_reenter = true, -- h:focus() puts the cursor back into the terminal window even right after a notice
  keys_alt = true, -- keys written <A-x> (or <M-x>)
  free_keys = true, -- a spec's free_keys = { "p", "g" } hands those keys to the plugin
  free_keys_tab = true, -- free_keys = { "<Tab>" } hands ⇥ to the plugin (the fold stays on za)
  input_history = true, -- ui.input { history = id | list }: ↑/↓ walk earlier entries
  preview_body_first = true, -- preview = { body_first = true }: the pane gives way before the body loses width
  preview_markdown = true, -- on_preview's cb takes { markdown = text }
  preview_styled = true, -- on_preview's cb takes { styled = { { { "text", "warn" }, … }, … } }
  hide_count = true, -- section.hide_count: the header has no (N)
  child_windows = true, -- a spec's parent = handle | true draws the window inside the parent's process (no process of its own)
}

--- Does the installed popup.nvim's `float.toast` take `close_on_activity`? (popup.nvim b28266f.)
--- Looked up once, on first use, by reading the function's own source file.
--- @return boolean
local function toast_close_on_activity()
  local ok, float = pcall(require, "popup.float")
  if not ok or type(float.toast) ~= "function" then
    return false
  end
  local src = debug.getinfo(float.toast, "S").source
  if src:sub(1, 1) ~= "@" then
    return false
  end
  local fh = io.open(src:sub(2), "r")
  if not fh then
    return false
  end
  local text = fh:read "*a"
  fh:close()
  return text:find("close_on_activity", 1, true) ~= nil
end

local lazy = { toast_close_on_activity = toast_close_on_activity }
local cache = {}

--- The table plugins read. It is a read-only proxy (`pairs` does not list it: use `list()`); the
--- one flag that depends on what is installed next to this plugin (`toast_close_on_activity`) is
--- looked up on first use.
M.features = setmetatable({}, {
  __index = function(_, name)
    local v = M.table[name]
    if v ~= nil then
      return v
    end
    local fn = lazy[name]
    if not fn then
      -- an unknown name is not a feature of this copy
      return false
    end
    if cache[name] == nil then
      cache[name] = fn()
    end
    return cache[name]
  end,
  __newindex = function()
    error("opentui.ui.features is read only", 2)
  end,
})

--- Every flag with its value, as a plain table (for a health check or a bug report).
--- @return table<string, boolean>
function M.list()
  local all = vim.deepcopy(M.table)
  for name in pairs(lazy) do
    all[name] = M.features[name]
  end
  return all
end

return M
