--- ui.features: every flag says what the validators and the module really do.
local ui = require "opentui.ui"
local features = require "opentui.features"

local function entry()
  local path = tmpdir() .. "/app.tsx"
  vim.fn.writefile({ "export default function main() { return null }" }, path)
  return path
end

local ROW = { id = "r", label = "row" }
local LIST = { id = "l", sections = { { id = "s", title = "S", rows = { ROW } } } }
local TABLE = { id = "t", columns = { { id = "c", title = "C" } }, rows = { { id = "r", cells = { c = "x" } } } }
local TREE = { id = "tr", rows = { ROW } }

--- Whether `fn` raises "unknown field" (as opposed to passing, or failing for another reason).
local function unknown_field(fn)
  local ok_, err = pcall(fn)
  if ok_ then
    return false
  end
  return tostring(err):find("unknown field", 1, true) ~= nil
end

local function with(base, k, v)
  return vim.tbl_extend("force", base, { [k] = v })
end

local spec = require "opentui.spec"
local pane = require "opentui.pane"
local dialog = require "opentui.dialog"

--- flag -> a function that uses the thing; it must not raise "unknown field" when the flag is true
--- and must raise it when the flag is false.
local PROBES = {
  intro = function()
    spec.normalize(with(LIST, "intro", { "help" }))
  end,
  columns = function()
    spec.normalize(with(LIST, "columns", 2))
  end,
  multi = function()
    spec.normalize(with(LIST, "multi", true))
  end,
  search = function()
    spec.normalize(with(LIST, "search", true))
  end,
  search_filter = function()
    spec.normalize(with(LIST, "search", "filter"))
  end,
  table_search_filter = function()
    pane.normalize("table", with(TABLE, "search", "filter"))
  end,
  start = function()
    spec.normalize(with(LIST, "start", "r"))
  end,
  esc = function()
    spec.normalize(with(LIST, "esc", "close"))
  end,
  groups = function()
    spec.normalize(with(LIST, "sections", { { id = "s", title = "S", groups = { { id = "g", rows = { ROW } } } } }))
  end,
  subtitle = function()
    spec.normalize(with(LIST, "sections", { { id = "s", title = "S", subtitle = "x", rows = { ROW } } }))
  end,
  section_style = function()
    spec.normalize(with(LIST, "section_style", "inline"))
  end,
  intro_title = function()
    spec.normalize(with(LIST, "intro_title", "list"))
  end,
  intro_collapsed = function()
    spec.normalize(with(LIST, "intro_collapsed", true))
  end,
  intro_segs = function()
    spec.normalize(with(LIST, "intro", { { segs = { { "a", "key" } } } }))
  end,
  row_columns = function()
    spec.normalize(with(LIST, "row_columns", { mode = 5, lhs_max = 22 }))
  end,
  label_min = function()
    spec.normalize(with(LIST, "label_min", 24))
  end,
  max_width = function()
    spec.normalize(with(LIST, "max_width", 96))
  end,
  select_desc = function()
    spec.normalize(with(LIST, "select_desc", "load"))
  end,
  hide_count = function()
    spec.normalize(with(LIST, "sections", { { id = "s", title = "S", hide_count = true, rows = { ROW } } }))
  end,
  free_keys = function()
    spec.normalize(with(LIST, "free_keys", { "g" }))
  end,
  input_history = function()
    dialog.normalize("input", { history = { "a" } })
  end,
  free_keys_tab = function()
    spec.normalize(with(LIST, "free_keys", { "<Tab>" }))
  end,
  keys_alt = function()
    spec.normalize(with(LIST, "keys", { { key = "<A-x>", desc = "x", action = "x" } }))
  end,
  preview_body_first = function()
    spec.normalize(with(LIST, "preview", { position = "right", on_preview = function() end, body_first = true }))
  end,
  table_cell_hl = function()
    pane.normalize("table", with(TABLE, "rows", { { id = "r", cells = { c = "x" }, cell_hl = { c = "warn" } } }))
  end,
  table_tree = function()
    pane.normalize(
      "table",
      with(
        TABLE,
        "rows",
        { { id = "r", cells = { c = "x" }, expanded = true, children = { { id = "k", cells = {} } } } }
      )
    )
  end,
  table_intro = function()
    pane.normalize("table", with(TABLE, "intro", { "lines" }))
  end,
  on_marks = function()
    spec.normalize(with(LIST, "on_marks", function() end))
    pane.normalize("table", with(TABLE, "on_marks", function() end))
    pane.normalize("tree", with(TREE, "on_marks", function() end))
  end,
  table_fill = function()
    pane.normalize("table", with(TABLE, "columns", { { id = "c", title = "C", fill = true } }))
  end,
  modal = function()
    spec.normalize(with(LIST, "modal", true))
  end,
  size = function()
    spec.normalize(with(with(LIST, "width", 40), "height", 10))
  end,
  renderer = function()
    spec.normalize(with(LIST, "renderer", "popup"))
  end,
  preview_pane = function()
    spec.normalize(with(LIST, "preview", { position = "right", on_preview = function() end }))
  end,
  on_expand = function()
    pane.normalize("tree", with(TREE, "on_expand", function() end))
  end,
  sort = function()
    pane.normalize("table", with(TABLE, "sort", { column = "c" }))
  end,
  key_priority = function()
    spec.normalize(with(LIST, "keys", { { key = "t", desc = "t", action = "t", priority = 2 } }))
  end,
  key_danger = function()
    spec.normalize(with(LIST, "keys", { { key = "D", desc = "d", action = "d", danger = true } }))
  end,
  key_confirm = function()
    spec.normalize(with(LIST, "keys", { { key = "D", desc = "d", action = "d", danger = true, confirm = false } }))
  end,
  key_when = function()
    spec.normalize(with(LIST, "keys", { { key = "t", desc = "t", action = "t", when = "target" } }))
  end,
  key_marks = function()
    spec.normalize(with(LIST, "keys", { { key = "D", desc = "d", action = "d", danger = true, marks = false } }))
  end,
  confirm_danger = function()
    dialog.normalize("confirm", { id = "c", danger = true, choices = { { key = "y", label = "yes" } } })
  end,
  input_secret = function()
    dialog.normalize("input", { id = "i", secret = true })
  end,
  input_validate = function()
    dialog.normalize("input", { id = "i", validate = function() end })
  end,
  input_complete = function()
    dialog.normalize("input", { id = "i", complete = function() end })
  end,
  form_number = function()
    dialog.normalize("form", { id = "f", fields = { { id = "n", label = "N", type = "number", value = 1 } } })
  end,
  form_choice = function()
    dialog.normalize(
      "form",
      { id = "f", fields = { { id = "n", label = "N", type = "choice", choices = { "a" }, value = "a" } } }
    )
  end,
  form_toggle = function()
    dialog.normalize("form", { id = "f", fields = { { id = "n", label = "N", type = "toggle", value = true } } })
  end,
  app_position = function()
    require("opentui.app").normalize { id = "p", entry = entry(), position = "right", size = 0.4 }
  end,
  app_full = function()
    require("opentui.app").normalize { id = "p", entry = entry(), position = "full" }
  end,
  app_modal = function()
    require("opentui.app").normalize { id = "p", entry = entry(), modal = false, focus_key = "<C-w>m" }
    ok(type(require("opentui.ui").focus) == "function", "ui.focus")
  end,
  app_handlers = function()
    require("opentui.app").normalize { id = "a", entry = entry(), handlers = { x = function() end } }
  end,
}

describe("ui.features", function()
  it("is the table plugins read, read only", function()
    eq(features.features, ui.features)
    local ok_, err = pcall(function()
      ui.features.esc = false
    end)
    eq(false, ok_)
    ok(tostring(err):find("read only", 1, true), err)
  end)

  it("every window kind that is a flag is a function on ui", function()
    for _, kind in ipairs {
      "list",
      "table",
      "tree",
      "tabs",
      "preview",
      "confirm",
      "input",
      "form",
      "app",
      "toast",
      "notice",
    } do
      eq(true, ui.features[kind], kind)
      ok(
        type(ui[kind]) == "function" or (type(ui[kind]) == "table" and getmetatable(ui[kind]).__call),
        kind .. " is callable"
      )
    end
  end)

  it("every field flag agrees with the validators (true: accepted; false: unknown field)", function()
    for flag, probe in pairs(PROBES) do
      if ui.features[flag] then
        local ok_, err = pcall(probe)
        ok(ok_, ("features.%s is true but the validator refuses it: %s"):format(flag, tostring(err)))
      else
        ok(
          unknown_field(probe),
          ("features.%s is false but the validator accepts it (or fails otherwise)"):format(flag)
        )
      end
    end
  end)

  it("every flag in the static table has a probe or is checked elsewhere in this file", function()
    local elsewhere = {
      list = true,
      table = true,
      tree = true,
      tabs = true,
      form_tab = true,
      preview = true,
      confirm = true,
      input = true,
      form = true,
      app = true,
      toast = true,
      notice = true,
      confirm_sync = true,
      toast_on_close = true,
      toast_top_right = true,
      close_restores_focus = true,
      preview_title = true,
      preview_yields = true,
      search_reveal = true,
      legend_select_desc = true,
      confirm_key_case = true,
      danger_hue = true,
      explicit_width = true, -- tests/spec/term_spec.lua
      toast_stack = true,
      notice_wait = true,
      notice_on_close = true,
      ensure_why = true, -- tests/spec/build_spec.lua
      app_script_emit = true, -- ts/test/driver_emit.test.tsx
      app_emit = true,
      app_resize = true,
      app_danger_title = true,
      app_log = true,
      tabs_dynamic = true, -- tests/spec/wave_e_spec.lua
      focus_reenter = true, -- tests/spec/wave_e_spec.lua
      preview_markdown = true, -- tests/spec/wave_e_spec.lua (pane.content)
      preview_styled = true,
      range_marks = true, -- ts/test/range_marks.test.ts
      filter_no_matches = true, -- ts/test/range_marks.test.ts
      table_reverse = true, -- ts/test/ui_table_tree.test.ts
      empty_patch = true, -- ts/test/ui_table_tree.test.ts and the patch ops in tests/spec/pane_spec.lua
      marks_read = true, -- the handle methods below
      app_mdreader = true, -- "the app library exports" below; behaviour in ts/test/mdreader.test.tsx
      mdreader_link_targets = true, -- ditto
      app_mdview = true, -- "the app library exports" below
      mdview_active = true, -- ditto: checked against ts/src/lib/mdview.tsx; behaviour in ts/test/mdview_wave_f.test.tsx
      mdview_render_block = true,
      mdview_search_highlight = true,
      mdview_headings = true,
      app_tree = true,
      app_section_list = true,
      busy = true,
      select = true,
      select_tab = true,
      dismiss_on = true, -- tests/spec/modal_event_spec.lua
      levels = true, -- tests/spec/levels_spec.lua
      confirm_yn = true, -- tests/spec/confirm_yn_spec.lua
      keys_all = true, -- tests/spec/modal_keys_spec.lua
      legend_config = true, -- tests/spec/legend_style_spec.lua
      rules = true, -- tests/spec/settings_spec.lua
      settings_window = true, -- tests/spec/settings_spec.lua
      child_windows = true, -- tests/spec/child_spec.lua
    }
    for flag in pairs(features.table) do
      ok(PROBES[flag] or elsewhere[flag], "no check for features." .. flag)
    end
  end)

  it("the handle methods behind the flags exist", function()
    local handle = getmetatable(setmetatable({}, nil))
    local rec = require("fake_host").rig()
    local h = ui.list(LIST)
    for flag, method in pairs {
      busy = "busy",
      select = "select",
      select_tab = "select_tab",
      app_emit = "emit",
      marks_read = "marks",
      tabs_dynamic = "add_tab",
    } do
      eq(true, ui.features[flag], flag)
      ok(type(h[method]) == "function", "handle:" .. method)
    end
    eq(nil, handle)
    ok(type(ui.confirm.sync) == "function")
    ok(require("opentui.log").show, "the log viewer behind app_log")
    ok(require("opentui.commands").subcommands.log, ":OpenTUI log")
    rec.done()
  end)

  it("the app library exports what app_mdview, the mdview_* flags, app_tree and app_section_list say", function()
    local root = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h:h:h")
    local lib = table.concat(vim.fn.readfile(root .. "/ts/src/lib/index.ts"), "\n")
    local ui_tsx = table.concat(vim.fn.readfile(root .. "/ts/src/lib/ui.tsx"), "\n")
    local mdview = table.concat(vim.fn.readfile(root .. "/ts/src/lib/mdview.tsx"), "\n")
    local mdreader = table.concat(vim.fn.readfile(root .. "/ts/src/lib/mdreader.tsx"), "\n")
    for flag, ok_ in pairs {
      app_mdview = lib:find('"./mdview.tsx"', 1, true)
        and mdview:find("export function MdView", 1, true)
        and mdview:find("export function syntaxStyle", 1, true),
      mdview_active = mdview:find("active?: boolean", 1, true),
      mdview_render_block = mdview:find("renderBlock?: MdRenderBlock", 1, true),
      mdview_search_highlight = mdview:find("highlightSpans", 1, true),
      mdview_headings = mdview:find("scrollToHeading(target", 1, true) and mdview:find("viewRef?:", 1, true),
      app_mdreader = lib:find('"./mdreader.tsx"', 1, true),
      mdreader_link_targets = mdreader:find("linkTargets?: boolean", 1, true),
      app_tree = lib:find('"./tree.tsx"', 1, true),
      app_section_list = ui_tsx:find("SectionList", 1, true) and lib:find('"./ui/Widget.tsx"', 1, true),
    } do
      eq(true, ui.features[flag], flag)
      ok(ok_, flag .. " is true but the library does not export it")
    end
  end)

  it("toast_close_on_activity follows the installed popup.nvim", function()
    local src = debug.getinfo(require("popup.float").toast, "S").source:sub(2)
    local fh = assert(io.open(src, "r"))
    local text = fh:read "*a"
    fh:close()
    eq(text:find("close_on_activity", 1, true) ~= nil, ui.features.toast_close_on_activity)
  end)

  it("an unknown name is false, and list() has every flag", function()
    eq(false, ui.features.teleport)
    local all = features.list()
    for k, v in pairs(features.table) do
      eq(v, all[k], k)
    end
    eq(ui.features.toast_close_on_activity, all.toast_close_on_activity)
  end)
end)
