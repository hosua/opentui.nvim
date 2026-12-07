--- Specs and event handling for the windows made of rows in a body: `ui.table`, `ui.tree`, `ui.tabs`
--- and `ui.preview`, plus the preview pane any list, table or tree may carry. The same split as
--- opentui.spec and opentui.dialog: validation with field-path errors, a local copy that keeps the
--- callbacks and each row's `data`, the wire form (no functions, no `data`), the patch operations
--- `handle:update` turns into messages, and what each event from the TUI does.
local specs = require "opentui.spec"
local keys_mod = require "opentui.keys"

local u = specs.util
local fail = u.fail

local M = {}

M.KINDS = { "table", "tree", "tabs" }

--- Tabs are picked with 1-9.
M.MAX_TABS = 9

--- Milliseconds before a preview or an expand that never answers shows an error.
M.TIMEOUT_MS = 5000
--- A preview shows at most this many lines of a file.
M.FILE_LINES = 400

local COMMON = {
  id = true,
  title = true,
  width = true,
  height = true,
  renderer = true,
  modal = true,
  on_close = true,
}

local function typename(v)
  return u.typename(v)
end

local function is_int(v, min)
  return type(v) == "number" and v % 1 == 0 and v >= (min or 0)
end

--------------------------------------------------------------------------------------------
-- rows: table
--------------------------------------------------------------------------------------------

local MAX_DEPTH = 64
local COLUMN = { id = true, title = true, width = true, align = true, sort = true, fill = true }
local TROW = {
  id = true,
  cells = true,
  sort = true,
  hl = true,
  marked = true,
  disabled = true,
  data = true,
  kind = true,
  cell_hl = true,
  children = true,
  expanded = true,
}

local function check_hl(hl, path)
  if hl == nil then
    return nil
  end
  u.expect_string(hl, path)
  if not vim.tbl_contains(specs.ROW_HL, hl) then
    fail(
      path,
      ("unknown token %q (a highlight group name is not allowed here; use one of %s)"):format(
        hl,
        table.concat(specs.ROW_HL, ", ")
      )
    )
  end
  return hl
end

local function normalize_columns(cols, path)
  if cols == nil then
    fail(path, "expected a non-empty list, got nil")
  end
  u.expect_list(cols, path)
  if #cols == 0 then
    fail(path, "expected a non-empty list, got an empty one")
  end
  local out, seen, filled = {}, {}, nil
  for i, c in ipairs(cols) do
    local p = ("%s[%d]"):format(path, i)
    if type(c) ~= "table" then
      fail(p, "expected a table, got " .. typename(c))
    end
    u.reject_unknown(c, COLUMN, p)
    local id = u.expect_string(c.id, p .. ".id")
    if seen[id] then
      fail(p .. ".id", ("duplicate column id %q (first used at %s)"):format(id, seen[id]))
    end
    seen[id] = p
    if c.width ~= nil and not is_int(c.width, 1) then
      fail(p .. ".width", "expected a whole number of cells >= 1, got " .. vim.inspect(c.width))
    end
    if c.align ~= nil and not vim.tbl_contains({ "left", "right", "center" }, c.align) then
      fail(p .. ".align", ('expected "left", "right" or "center", got %s'):format(vim.inspect(c.align)))
    end
    out[i] = {
      id = id,
      title = c.title == nil and id or u.expect_string(c.title, p .. ".title", { empty = true }),
      width = c.width,
      align = c.align,
      sort = u.optional_bool(c.sort, p .. ".sort"),
      fill = u.optional_bool(c.fill, p .. ".fill"),
    }
    if out[i].fill then
      if filled then
        fail(p .. ".fill", ("only one column may fill the width (columns[%d] already does)"):format(filled))
      end
      if c.width ~= nil then
        fail(p .. ".fill", "a column with a fixed width cannot also fill the rest")
      end
      filled = i
    end
  end
  return out
end

local normalize_table_rows

local function normalize_table_row(r, path, columns, seen, depth)
  depth = depth or 0
  if type(r) ~= "table" then
    fail(path, "expected a table, got " .. typename(r))
  end
  if depth > MAX_DEPTH then
    fail(path, ("nested deeper than %d levels"):format(MAX_DEPTH))
  end
  u.reject_unknown(r, TROW, path)
  local id = u.expect_string(r.id, path .. ".id")
  if seen[id] then
    fail(path .. ".id", ("duplicate row id %q (first used at %s)"):format(id, seen[id]))
  end
  seen[id] = path
  local known = {}
  for _, c in ipairs(columns) do
    known[c.id] = true
  end
  local cells = {}
  if r.cells ~= nil then
    if type(r.cells) ~= "table" then
      fail(path .. ".cells", "expected a table keyed by column id, got " .. typename(r.cells))
    end
    for k, v in pairs(r.cells) do
      if not known[k] then
        fail(path .. ".cells." .. tostring(k), "no such column")
      end
      if type(v) ~= "string" and type(v) ~= "number" then
        fail(path .. ".cells." .. k, "expected string or number, got " .. typename(v))
      end
      cells[k] = tostring(v)
    end
  end
  for _, c in ipairs(columns) do
    cells[c.id] = cells[c.id] or ""
  end
  local sort
  if r.sort ~= nil then
    if type(r.sort) ~= "table" then
      fail(path .. ".sort", "expected a table keyed by column id, got " .. typename(r.sort))
    end
    sort = {}
    for k, v in pairs(r.sort) do
      if not known[k] then
        fail(path .. ".sort." .. tostring(k), "no such column")
      end
      if type(v) ~= "string" and type(v) ~= "number" then
        fail(path .. ".sort." .. k, "expected string or number, got " .. typename(v))
      end
      sort[k] = v
    end
  end
  -- a colour for single cells, by column id (`cell_hl = { kind = "warn" }`); the rest of the row keeps `hl`
  local cell_hl
  if r.cell_hl ~= nil then
    if type(r.cell_hl) ~= "table" then
      fail(path .. ".cell_hl", "expected a table keyed by column id, got " .. typename(r.cell_hl))
    end
    cell_hl = {}
    for k, v in pairs(r.cell_hl) do
      if not known[k] then
        fail(path .. ".cell_hl." .. tostring(k), "no such column")
      end
      cell_hl[k] = check_hl(v, path .. ".cell_hl." .. k)
    end
    if next(cell_hl) == nil then
      cell_hl = nil
    end
  end
  local out = {
    id = id,
    cells = cells,
    sort = sort and next(sort) ~= nil and sort or nil,
    hl = check_hl(r.hl, path .. ".hl"),
    cell_hl = cell_hl,
    marked = u.optional_bool(r.marked, path .. ".marked"),
    disabled = u.optional_bool(r.disabled, path .. ".disabled"),
    kind = u.optional_string(r.kind, path .. ".kind"),
    expanded = u.optional_bool(r.expanded, path .. ".expanded"),
    data = r.data,
  }
  -- rows folded under this one (a tree table): sorted among themselves, drawn indented
  if r.children ~= nil then
    u.expect_list(r.children, path .. ".children")
    out.children = {}
    for i, c in ipairs(r.children) do
      out.children[i] = normalize_table_row(c, ("%s.children[%d]"):format(path, i), columns, seen, depth + 1)
    end
  end
  return out
end

function normalize_table_rows(rows, path, columns, seen)
  if rows == "loading" then
    return "loading"
  end
  u.expect_list(rows, path)
  local out = {}
  for i, r in ipairs(rows) do
    out[i] = normalize_table_row(r, ("%s[%d]"):format(path, i), columns, seen, 0)
  end
  return out
end

--- Every row of a table in order, depth first (children after their row).
--- @param rows table[]|string
--- @param fn fun(row: table, depth: integer)
local function each_table_row(rows, fn, depth)
  if rows == "loading" then
    return
  end
  depth = depth or 0
  for _, r in ipairs(rows) do
    fn(r, depth)
    if r.children then
      each_table_row(r.children, fn, depth + 1)
    end
  end
end

local function normalize_sort(s, columns, path)
  if s == nil or s == false then
    return nil
  end
  if type(s) ~= "table" then
    fail(path, "expected a table { column, dir }, got " .. typename(s))
  end
  u.reject_unknown(s, { column = true, dir = true }, path)
  u.expect_string(s.column, path .. ".column")
  local found = false
  for _, c in ipairs(columns) do
    found = found or c.id == s.column
  end
  if not found then
    fail(path .. ".column", ("no such column %q"):format(s.column))
  end
  local dir = s.dir == nil and "asc" or s.dir
  if dir ~= "asc" and dir ~= "desc" then
    fail(path .. ".dir", ('expected "asc" or "desc", got %s'):format(vim.inspect(s.dir)))
  end
  return { column = s.column, dir = dir }
end

--------------------------------------------------------------------------------------------
-- rows: tree
--------------------------------------------------------------------------------------------

local NODE = {
  id = true,
  label = true,
  hint = true,
  hl = true,
  marked = true,
  disabled = true,
  data = true,
  kind = true,
  children = true,
  lazy = true,
  expanded = true,
}

local function normalize_node(n, path, seen, depth, lazy_ok)
  if type(n) ~= "table" then
    fail(path, "expected a table, got " .. typename(n))
  end
  if depth > MAX_DEPTH then
    fail(path, ("nested deeper than %d levels"):format(MAX_DEPTH))
  end
  u.reject_unknown(n, NODE, path)
  local id = u.expect_string(n.id, path .. ".id")
  if seen[id] then
    fail(path .. ".id", ("duplicate row id %q (first used at %s)"):format(id, seen[id]))
  end
  seen[id] = path
  local lazy = u.optional_bool(n.lazy, path .. ".lazy")
  if lazy and n.children ~= nil then
    fail(path .. ".lazy", "a lazy node has no children yet: give `children` or `lazy`, not both")
  end
  if lazy and not lazy_ok then
    fail(path .. ".lazy", "needs `on_expand` on the tree")
  end
  local expanded = u.optional_bool(n.expanded, path .. ".expanded")
  if expanded and lazy then
    fail(path .. ".expanded", "a lazy node cannot start open: it has nothing to show until asked")
  end
  local out = {
    id = id,
    label = u.expect_string(n.label, path .. ".label", { empty = true }),
    hint = u.optional_string(n.hint, path .. ".hint"),
    hl = check_hl(n.hl, path .. ".hl"),
    marked = u.optional_bool(n.marked, path .. ".marked"),
    disabled = u.optional_bool(n.disabled, path .. ".disabled"),
    kind = u.optional_string(n.kind, path .. ".kind"),
    lazy = lazy,
    expanded = expanded,
    data = n.data,
  }
  if n.children ~= nil then
    u.expect_list(n.children, path .. ".children")
    out.children = {}
    for i, c in ipairs(n.children) do
      out.children[i] = normalize_node(c, ("%s.children[%d]"):format(path, i), seen, depth + 1, lazy_ok)
    end
  end
  return out
end

local function normalize_nodes(rows, path, seen, lazy_ok)
  if rows == "loading" then
    return "loading"
  end
  u.expect_list(rows, path)
  local out = {}
  for i, n in ipairs(rows) do
    out[i] = normalize_node(n, ("%s[%d]"):format(path, i), seen, 0, lazy_ok)
  end
  return out
end

--- Every node of a tree in order, depth first.
--- @param rows table[]|string
--- @param fn fun(node: table, parent: table|nil)
local function each_node(rows, fn, parent)
  if rows == "loading" then
    return
  end
  for _, n in ipairs(rows) do
    fn(n, parent)
    if n.children then
      each_node(n.children, fn, n)
    end
  end
end

local function wire_node(n)
  local out = {
    id = n.id,
    label = n.label,
    hint = n.hint,
    hl = n.hl,
    marked = n.marked,
    disabled = n.disabled,
    kind = n.kind,
    lazy = n.lazy,
    expanded = n.expanded,
  }
  if n.children then
    out.children = {}
    for i, c in ipairs(n.children) do
      out.children[i] = wire_node(c)
    end
  end
  return out
end

local function wire_nodes(rows)
  if rows == "loading" then
    return rows
  end
  local out = {}
  for i, n in ipairs(rows) do
    out[i] = wire_node(n)
  end
  return out
end

local function wire_table_rows(rows)
  if rows == "loading" then
    return rows
  end
  local out = {}
  for i, r in ipairs(rows) do
    out[i] = {
      id = r.id,
      cells = r.cells,
      sort = r.sort,
      hl = r.hl,
      cell_hl = r.cell_hl,
      marked = r.marked,
      disabled = r.disabled,
      kind = r.kind,
      expanded = r.expanded,
      children = r.children and wire_table_rows(r.children) or nil,
    }
  end
  return out
end

--------------------------------------------------------------------------------------------
-- normalize
--------------------------------------------------------------------------------------------

local FIELDS = {
  table = {
    columns = true,
    rows = true,
    sort = true,
    multi = true,
    search = true,
    esc = true,
    empty = true,
    intro = true,
    keys = true,
    preview = true,
    select_desc = true,
    on_select = true,
    on_action = true,
    on_marks = true,
    free_keys = true,
  },
  tree = {
    rows = true,
    multi = true,
    search = true,
    esc = true,
    empty = true,
    keys = true,
    preview = true,
    select_desc = true,
    on_select = true,
    on_action = true,
    on_marks = true,
    free_keys = true,
    on_expand = true,
  },
  tabs = { tabs = true, active = true, on_tab = true, esc = true, keys = true, on_action = true },
  -- ui.preview: a flat list of rows with a pane that is always there
  preview = {
    rows = true,
    multi = true,
    search = true,
    esc = true,
    empty = true,
    keys = true,
    position = true,
    size = true,
    body_first = true,
    select_desc = true,
    on_select = true,
    on_action = true,
    on_marks = true,
    free_keys = true,
    on_preview = true,
    on_expand = true,
  },
}

local function normalize_keys(spec, norm, opts)
  norm.keys = {}
  if spec.keys ~= nil then
    u.expect_list(spec.keys, "keys")
    for i, k in ipairs(spec.keys) do
      norm.keys[i] = u.normalize_key(k, ("keys[%d]"):format(i), {
        kind = norm.kind,
        multi = norm.multi,
        preview = norm.preview ~= nil,
        tabbed = opts.tabbed,
        free = norm.free_keys,
      })
    end
  end
end

local function collect_marks(norm)
  norm.marked = {}
  if norm.kind == "table" and norm.rows ~= "loading" then
    each_table_row(norm.rows, function(r)
      if r.marked then
        norm.marked[#norm.marked + 1] = r.id
      end
    end)
  elseif norm.kind == "tree" then
    each_node(norm.rows, function(n)
      if n.marked then
        norm.marked[#norm.marked + 1] = n.id
      end
    end)
  end
end

local function check_window(spec, norm)
  if not vim.tbl_contains({ "auto", "opentui", "popup" }, norm.renderer) then
    fail("renderer", ('expected "auto", "opentui" or "popup", got %s'):format(vim.inspect(norm.renderer)))
  end
  for _, dim in ipairs { "width", "height" } do
    local v = spec[dim]
    if v ~= nil then
      if type(v) ~= "number" or v <= 0 then
        fail(dim, "expected a number > 0, got " .. vim.inspect(v))
      end
      norm[dim] = v
    end
  end
end

--- The lines above a table's header: a list of strings or styled segments (`{ segs = { { "text", "warn" } } }`).
--- @return table|nil lines
function M.normalize_intro(v, path)
  if v == nil then
    return nil
  end
  u.expect_list(v, path)
  local out = {}
  for i, line in ipairs(v) do
    out[i] = u.normalize_intro_line(line, ("%s[%d]"):format(path, i))
  end
  return out
end

local function normalize_body(kind, spec, opts)
  local fields = FIELDS[kind]
  -- Inside a tab the window-level fields belong to the tabs window.
  local top = opts.child and vim.tbl_extend("force", { id = true, kind = true }, fields)
    or vim.tbl_extend("force", COMMON, fields)
  u.reject_unknown(spec, top, "spec")
  local real = kind == "preview" and "tree" or kind
  local norm = {
    kind = real,
    id = u.expect_string(spec.id == nil and opts.default_id or spec.id, "id"),
    title = u.optional_string(spec.title, "title"),
    multi = u.optional_bool(spec.multi, "multi") or false,
    search = false,
    esc = u.normalize_esc(spec.esc, "esc"),
    empty = u.optional_string(spec.empty, "empty"),
    select_desc = spec.select_desc ~= nil and u.expect_string(spec.select_desc, "select_desc") or nil,
    modal = u.optional_bool(spec.modal, "modal"),
    renderer = spec.renderer == nil and "auto" or spec.renderer,
    on_select = u.callback(spec.on_select, "on_select"),
    on_action = u.callback(spec.on_action, "on_action"),
    on_marks = u.callback(spec.on_marks, "on_marks"),
    on_close = u.callback(spec.on_close, "on_close"),
    free_keys = u.normalize_free_keys(spec.free_keys, "free_keys"),
  }
  -- `search = "filter"` narrows a table's rows as you type (features.table_search_filter)
  if real == "table" and (spec.search == "filter" or spec.search == "jump") then
    norm.search = true
    norm.search_mode = spec.search == "filter" and "filter" or nil
  else
    norm.search = u.optional_bool(spec.search, "search") or false
  end
  check_window(spec, norm)
  if kind == "preview" then
    norm.preview = u.normalize_preview(
      { position = spec.position, size = spec.size, on_preview = spec.on_preview, body_first = spec.body_first },
      "spec"
    )
  else
    norm.preview = u.normalize_preview(spec.preview, "preview")
  end
  if spec.rows == nil then
    fail("rows", 'expected a list or "loading", got nil')
  end
  local seen = {}
  if real == "table" then
    norm.columns = normalize_columns(spec.columns, "columns")
    norm.rows = normalize_table_rows(spec.rows, "rows", norm.columns, seen)
    norm.sort = normalize_sort(spec.sort, norm.columns, "sort")
    norm.intro = M.normalize_intro(spec.intro, "intro")
  else
    norm.on_expand = u.callback(spec.on_expand, "on_expand")
    norm.rows = normalize_nodes(spec.rows, "rows", seen, norm.on_expand ~= nil)
  end
  normalize_keys(spec, norm, opts)
  collect_marks(norm)
  return norm
end

local TAB = { id = true, title = true, kind = true, spec = true }

--- The kind of a tab's body: `kind` if given, else what its fields say.
local function child_kind(t, path)
  local spec = t.spec
  local kind = t.kind or spec.kind
  if kind ~= nil then
    if not vim.tbl_contains({ "list", "table", "tree", "form" }, kind) then
      fail(path .. ".kind", ('expected "list", "table", "tree" or "form", got %s'):format(vim.inspect(kind)))
    end
    return kind
  end
  if spec.fields ~= nil then
    return "form"
  elseif spec.sections ~= nil or spec.groups ~= nil then
    return "list"
  elseif spec.columns ~= nil then
    return "table"
  elseif spec.rows ~= nil then
    return "tree"
  end
  fail(
    path .. ".spec",
    "cannot tell the kind of this tab: give `sections` (a list), `columns` (a table), `rows` (a tree) or `fields` (a form), or a `kind`"
  )
end

local function list_marks(res)
  res.marked = {}
  for _, s in ipairs(res.sections) do
    if s.rows ~= "loading" then
      for _, r in ipairs(s.rows) do
        if r.marked then
          res.marked[#res.marked + 1] = r.id
        end
      end
    end
  end
end

--- One entry of a tabs window: `{ id, title, spec }`. `seen` maps the ids taken so far to where they were
--- first used. Raises with the field path (`path` names the entry).
local function normalize_tab(t, path, esc, seen)
  if type(t) ~= "table" then
    fail(path, "expected a table, got " .. typename(t))
  end
  u.reject_unknown(t, TAB, path)
  local id = u.expect_string(t.id, path .. ".id")
  if id:find(".", 1, true) then
    fail(path .. ".id", "a tab id cannot contain a dot (patches address a tab as tabs.<id>.…)")
  end
  if seen[id] then
    fail(path .. ".id", ("duplicate tab id %q (first used at %s)"):format(id, seen[id]))
  end
  seen[id] = path
  if type(t.spec) ~= "table" then
    fail(path .. ".spec", "expected a table, got " .. typename(t.spec))
  end
  local kind = child_kind(t, path)
  -- A shallow copy: callbacks stay the plugin's own functions.
  local child_spec = vim.tbl_extend("force", {}, t.spec)
  child_spec.kind = nil
  -- `esc` on the tabs window is the default of every tab
  if child_spec.esc == nil then
    child_spec.esc = esc
  end
  local ok, res
  if kind == "list" then
    ok, res = pcall(specs.normalize, child_spec, { tabbed = true, default_id = id })
  elseif kind == "form" then
    -- a form tab takes the form's own fields; `esc` belongs to the window
    child_spec.esc = nil
    ok, res = pcall(require("opentui.dialog").normalize, "form", child_spec)
  else
    ok, res = pcall(normalize_body, kind, child_spec, { child = true, tabbed = true, default_id = id })
  end
  if not ok then
    local msg = tostring(res):gsub("^spec%.", "")
    error(path .. ".spec." .. msg, 0)
  end
  if kind == "list" then
    list_marks(res)
  end
  return { id = id, title = u.expect_string(t.title, path .. ".title"), spec = res }
end

--- The prefix of a tabs-level key's action on the wire: the event comes back as `tabs:<action>` and
--- runs the window's own `on_action`, so a tab's own action of the same name stays unambiguous.
M.TABS_PREFIX = "tabs:"

--- Add the window's `keys` to a tab's body (every tab shows them in its legend). A tab's own key
--- wins: one on the same key is kept and the window's is left out; so is a key the body owns (`s` of a
--- table). A form tab takes none.
--- @param norm table the tabs window
--- @param tab table a normalised tab
function M.merge_tab_keys(norm, tab)
  local body = tab.spec
  if not norm.tab_keys or #norm.tab_keys == 0 or body.kind == "form" then
    return
  end
  local taken = {}
  for _, k in ipairs(body.keys or {}) do
    taken[keys_mod.to_tui(k.key)] = true
  end
  body.keys = body.keys or {}
  for _, k in ipairs(norm.tab_keys) do
    local name = keys_mod.to_tui(k.key)
    local reserved = keys_mod.is_reserved_in(k.key, {
      kind = body.kind,
      multi = body.multi,
      preview = body.preview ~= nil,
      tabbed = true,
      free = body.free_keys,
    })
    if not taken[name] and not reserved then
      local copy = vim.deepcopy(k)
      copy.action = M.TABS_PREFIX .. k.action
      body.keys[#body.keys + 1] = copy
    end
  end
end

local function normalize_tabs(spec)
  u.reject_unknown(spec, vim.tbl_extend("force", COMMON, FIELDS.tabs), "spec")
  u.normalize_esc(spec.esc, "esc")
  local norm = {
    kind = "tabs",
    id = u.expect_string(spec.id, "id"),
    title = u.optional_string(spec.title, "title"),
    modal = u.optional_bool(spec.modal, "modal"),
    renderer = spec.renderer == nil and "auto" or spec.renderer,
    on_tab = u.callback(spec.on_tab, "on_tab"),
    on_close = u.callback(spec.on_close, "on_close"),
    esc = u.normalize_esc(spec.esc, "esc"),
    on_action = u.callback(spec.on_action, "on_action"),
    tabs = {},
  }
  -- `keys` of the window: the legend of every tab shows them (a tab's own keys win)
  norm.tab_keys = {}
  if spec.keys ~= nil then
    u.expect_list(spec.keys, "keys")
    for i, k in ipairs(spec.keys) do
      norm.tab_keys[i] = u.normalize_key(k, ("keys[%d]"):format(i), { kind = "tabs", tabbed = true })
    end
  end
  if norm.on_action and #norm.tab_keys == 0 then
    fail("on_action", "only with keys")
  end
  check_window(spec, norm)
  if spec.tabs == nil then
    fail("tabs", "expected a non-empty list, got nil")
  end
  u.expect_list(spec.tabs, "tabs")
  if #spec.tabs == 0 then
    fail("tabs", "expected a non-empty list, got an empty one")
  end
  if #spec.tabs > M.MAX_TABS then
    fail("tabs", ("at most %d tabs (they are picked with 1-9), got %d"):format(M.MAX_TABS, #spec.tabs))
  end
  local seen = {}
  for i, t in ipairs(spec.tabs) do
    local path = ("tabs[%d]"):format(i)
    norm.tabs[i] = normalize_tab(t, path, spec.esc, seen)
    M.merge_tab_keys(norm, norm.tabs[i])
  end
  if spec.active ~= nil then
    u.expect_string(spec.active, "active")
    if not seen[spec.active] then
      fail("active", ("no tab with id %q"):format(spec.active))
    end
    norm.active = spec.active
  else
    norm.active = norm.tabs[1].id
  end
  return norm
end

--- Validate a spec of kind table, tree, preview or tabs. Raises with the field path. A `preview`
--- spec is a tree whose pane is always there.
--- @param kind "table"|"tree"|"preview"|"tabs"
--- @param spec table
--- @return table norm
function M.normalize(kind, spec)
  if type(spec) ~= "table" then
    fail("spec", "expected a table, got " .. typename(spec))
  end
  if kind == "tabs" then
    return normalize_tabs(spec)
  end
  return normalize_body(kind, spec, {})
end

--- Like normalize, but returns `nil, err` instead of raising.
function M.check(kind, spec)
  local ok, res = pcall(M.normalize, kind, spec)
  if ok then
    return res
  end
  return nil, tostring(res)
end

--------------------------------------------------------------------------------------------
-- wire
--------------------------------------------------------------------------------------------

local function wire_keys(norm)
  local ks = {}
  for i, k in ipairs(norm.keys) do
    ks[i] = { key = k.key, desc = k.desc, action = k.action, priority = k.priority, danger = k.danger }
  end
  return ks
end

--- The `spec` of the `mount` message of one body (no functions, no `data`).
--- @param norm table
--- @return table
function M.wire_body(norm)
  if norm.kind == "list" then
    return specs.wire(norm)
  elseif norm.kind == "form" then
    return require("opentui.dialog").wire(norm)
  end
  local out = {
    kind = norm.kind,
    id = norm.id,
    title = norm.title,
    multi = norm.multi,
    search = norm.search,
    search_mode = norm.search_mode,
    esc = norm.esc,
    empty = norm.empty,
    select_desc = norm.select_desc,
    free_keys = norm.free_keys,
    keys = wire_keys(norm),
    preview = specs.wire_preview(norm.preview),
    has_on_select = norm.on_select ~= nil,
    has_on_action = norm.on_action ~= nil,
    has_on_close = norm.on_close ~= nil,
  }
  if norm.kind == "table" then
    out.columns = vim.deepcopy(norm.columns)
    out.rows = wire_table_rows(norm.rows)
    out.sort = norm.sort and vim.deepcopy(norm.sort) or nil
    out.intro = norm.intro and vim.deepcopy(norm.intro) or nil
  else
    out.rows = wire_nodes(norm.rows)
    out.has_on_expand = norm.on_expand ~= nil
  end
  return out
end

--- The `spec` of the `mount` message of a table, tree or tabs window.
--- @param norm table
--- @return table
function M.wire(norm)
  if norm.kind ~= "tabs" then
    return M.wire_body(norm)
  end
  local tabs = {}
  for i, t in ipairs(norm.tabs) do
    tabs[i] = { id = t.id, title = t.title, spec = M.wire_body(t.spec) }
  end
  return {
    kind = "tabs",
    id = norm.id,
    title = norm.title,
    active = norm.active,
    tabs = tabs,
    has_on_tab = norm.on_tab ~= nil,
    has_on_close = norm.on_close ~= nil,
  }
end

--------------------------------------------------------------------------------------------
-- lookups
--------------------------------------------------------------------------------------------

--- The body (the window itself, or the tab's) an event or patch is about, and the tab.
--- @param norm table
--- @param tab string|nil the tab id; the active tab when nil
--- @return table|nil body, table|nil tab
function M.body(norm, tab)
  if norm.kind ~= "tabs" then
    return norm
  end
  for _, t in ipairs(norm.tabs) do
    if t.id == (tab or norm.active) then
      return t.spec, t
    end
  end
end

--- The row of a body by id (a list row, a table row or a tree node), and for a list its section.
--- @return table|nil row, table|nil section
function M.find_row(body, id)
  if id == nil then
    return nil
  end
  if body.kind == "form" then
    return nil
  elseif body.kind == "list" then
    return specs.find_row(body, id)
  elseif body.kind == "table" then
    local found
    each_table_row(body.rows, function(r)
      if r.id == id then
        found = r
      end
    end)
    return found
  else
    local found
    each_node(body.rows, function(n)
      if n.id == id then
        found = n
      end
    end)
    return found
  end
end

--- Every row id of a body.
--- @return table<string, boolean>
local function ids_of(body)
  local out = {}
  if body.kind == "form" then
    return out
  elseif body.kind == "list" then
    for _, s in ipairs(body.sections) do
      if s.rows ~= "loading" then
        for _, r in ipairs(s.rows) do
          out[r.id] = true
        end
      end
    end
  elseif body.kind == "table" then
    each_table_row(body.rows, function(r)
      out[r.id] = true
    end)
  else
    each_node(body.rows, function(n)
      out[n.id] = true
    end)
  end
  return out
end

--------------------------------------------------------------------------------------------
-- patch
--------------------------------------------------------------------------------------------

local function prefix_of(norm, tab)
  return norm.kind == "tabs" and ("tabs.%s."):format(tab) or ""
end

local function set_marks(body, ids, path)
  u.expect_list(ids, path)
  for i, id in ipairs(ids) do
    u.expect_string(id, ("%s[%d]"):format(path, i))
  end
  body.marked = vim.deepcopy(ids)
  return { path = "marks", value = vim.deepcopy(ids) }
end

local function body_ops(body, patch, path)
  if body.kind == "form" then
    return require("opentui.dialog").patch_ops(body, patch)
  end
  local ops = {}
  if patch.title ~= nil then
    body.title = u.expect_string(patch.title, path .. ".title", { empty = true })
    ops[#ops + 1] = { path = "title", value = body.title }
  end
  if body.kind == "list" then
    if patch.sections ~= nil then
      for _, op in ipairs(specs.patch_ops(body, { sections = patch.sections })) do
        ops[#ops + 1] = op
      end
    end
  else
    if patch.empty ~= nil then
      -- `empty = false` takes the text away (the default comes back)
      if patch.empty == false then
        body.empty = nil
        ops[#ops + 1] = { path = "empty", value = vim.NIL }
      else
        body.empty = u.expect_string(patch.empty, path .. ".empty", { empty = true })
        ops[#ops + 1] = { path = "empty", value = body.empty }
      end
    end
    if patch.intro ~= nil then
      if body.kind ~= "table" then
        fail(path .. ".intro", "only a table has an intro")
      end
      if patch.intro == false then
        body.intro = nil
        ops[#ops + 1] = { path = "intro", value = vim.NIL }
      else
        body.intro = M.normalize_intro(patch.intro, path .. ".intro")
        ops[#ops + 1] = { path = "intro", value = vim.deepcopy(body.intro) }
      end
    end
    if patch.rows ~= nil then
      local seen = {}
      if body.kind == "table" then
        body.rows = normalize_table_rows(patch.rows, path .. ".rows", body.columns, seen)
        ops[#ops + 1] = { path = "rows", value = wire_table_rows(body.rows) }
      else
        body.rows = normalize_nodes(patch.rows, path .. ".rows", seen, body.on_expand ~= nil)
        ops[#ops + 1] = { path = "rows", value = wire_nodes(body.rows) }
      end
      -- Marks of rows that are gone are dropped on both sides.
      local live = ids_of(body)
      body.marked = vim.tbl_filter(function(id)
        return live[id]
      end, body.marked or {})
    end
    if patch.sort ~= nil then
      if body.kind ~= "table" then
        fail(path .. ".sort", "only a table sorts")
      end
      body.sort = normalize_sort(patch.sort, body.columns, path .. ".sort")
      ops[#ops + 1] = { path = "sort", value = body.sort and vim.deepcopy(body.sort) or vim.NIL }
    end
  end
  if patch.marks ~= nil then
    ops[#ops + 1] = set_marks(body, patch.marks, path .. ".marks")
  end
  if patch.cursor ~= nil then
    u.expect_string(patch.cursor, path .. ".cursor")
    if not ids_of(body)[patch.cursor] then
      fail(path .. ".cursor", ("no row with id %q"):format(patch.cursor))
    end
    ops[#ops + 1] = { path = "cursor", value = patch.cursor }
  end
  return ops
end

local BODY_PATCH = { title = true, rows = true, sort = true, marks = true, cursor = true, empty = true, intro = true }
local LIST_PATCH = { title = true, sections = true, marks = true, cursor = true }
local FORM_PATCH = { title = true, values = true }

local TAB_OPTS = { index = true, select = true }

--- Take a tab out of a tabs window (the local copy) and say so to the TUI. The active tab goes to its
--- right neighbour, else its left; the last tab stays.
--- @return table op
function M.remove_tab_op(norm, id)
  u.expect_string(id, "patch.remove_tab")
  local at
  for i, t in ipairs(norm.tabs) do
    if t.id == id then
      at = i
    end
  end
  if not at then
    fail("patch.remove_tab", ("no tab with id %q"):format(id))
  end
  if #norm.tabs == 1 then
    fail("patch.remove_tab", ("%q is the only tab: a tabs window keeps at least one"):format(id))
  end
  table.remove(norm.tabs, at)
  if norm.active == id then
    norm.active = (norm.tabs[at] or norm.tabs[at - 1]).id
  end
  return { path = "tab_remove", value = id }
end

--- Put a tab into a tabs window: `{ id, title, spec, index = n (default: last), select = true }`.
--- @return table[] ops
function M.add_tab_ops(norm, t)
  local path = "patch.add_tab"
  if type(t) ~= "table" then
    fail(path, "expected a table, got " .. typename(t))
  end
  if #norm.tabs >= M.MAX_TABS then
    fail(path, ("at most %d tabs (they are picked with 1-9)"):format(M.MAX_TABS))
  end
  local entry = {}
  for k, v in pairs(t) do
    if not TAB_OPTS[k] then
      entry[k] = v
    end
  end
  for k in pairs(t) do
    if not TAB_OPTS[k] and not TAB[k] then
      fail(path .. "." .. tostring(k), "unknown field")
    end
  end
  local seen = {}
  for i, x in ipairs(norm.tabs) do
    seen[x.id] = ("tabs[%d]"):format(i)
  end
  local tab = normalize_tab(entry, path, norm.esc, seen)
  M.merge_tab_keys(norm, tab)
  local index = #norm.tabs + 1
  if t.index ~= nil then
    if type(t.index) ~= "number" or t.index % 1 ~= 0 or t.index < 1 or t.index > #norm.tabs + 1 then
      fail(
        path .. ".index",
        ("expected a whole number from 1 to %d, got %s"):format(#norm.tabs + 1, vim.inspect(t.index))
      )
    end
    index = t.index
  end
  local select = u.optional_bool(t.select, path .. ".select")
  table.insert(norm.tabs, index, tab)
  local ops = {
    {
      path = "tab_add",
      value = { tab = { id = tab.id, title = tab.title, spec = M.wire_body(tab.spec) }, index = index },
    },
  }
  if select then
    norm.active = tab.id
    ops[#ops + 1] = { path = "active", value = tab.id }
  end
  return ops
end

--- Ops for `handle:update(patch)` of a table, tree or tabs window, applied to the local copy.
--- Table and tree: `{ title, rows, sort, marks, cursor }`. Tabs: `{ title, active, tabs = { [id] = <body patch> } }`.
--- @param norm table
--- @param patch table
--- @return table[] ops
function M.patch_ops(norm, patch)
  if type(patch) ~= "table" then
    fail("patch", "expected a table, got " .. typename(patch))
  end
  if norm.kind ~= "tabs" then
    u.reject_unknown(patch, BODY_PATCH, "patch")
    return body_ops(norm, patch, "patch")
  end
  u.reject_unknown(patch, { title = true, active = true, tabs = true, add_tab = true, remove_tab = true }, "patch")
  local ops = {}
  if patch.remove_tab ~= nil then
    ops[#ops + 1] = M.remove_tab_op(norm, patch.remove_tab)
  end
  if patch.add_tab ~= nil then
    for _, op in ipairs(M.add_tab_ops(norm, patch.add_tab)) do
      ops[#ops + 1] = op
    end
  end
  if patch.title ~= nil then
    norm.title = u.expect_string(patch.title, "patch.title", { empty = true })
    ops[#ops + 1] = { path = "title", value = norm.title }
  end
  if patch.active ~= nil then
    u.expect_string(patch.active, "patch.active")
    if not M.body(norm, patch.active) then
      fail("patch.active", ("no tab with id %q"):format(patch.active))
    end
    norm.active = patch.active
    ops[#ops + 1] = { path = "active", value = patch.active }
  end
  if patch.tabs ~= nil then
    if type(patch.tabs) ~= "table" then
      fail("patch.tabs", "expected a table keyed by tab id")
    end
    local ids = vim.tbl_keys(patch.tabs)
    table.sort(ids)
    for _, id in ipairs(ids) do
      local body = M.body(norm, id)
      if not body then
        fail("patch.tabs." .. tostring(id), "no such tab")
      end
      local tp = patch.tabs[id]
      if type(tp) ~= "table" then
        fail("patch.tabs." .. id, "expected a table, got " .. typename(tp))
      end
      u.reject_unknown(
        tp,
        body.kind == "list" and LIST_PATCH or (body.kind == "form" and FORM_PATCH or BODY_PATCH),
        "patch.tabs." .. id
      )
      for _, op in ipairs(body_ops(body, tp, "patch.tabs." .. id)) do
        ops[#ops + 1] = { path = prefix_of(norm, id) .. op.path, value = op.value }
      end
    end
  end
  return ops
end

--- `handle:set_rows(...)` as a patch for a table, tree or tabs window.
---   table, tree:  set_rows(rows)  or  set_rows(nil, rows)
---   tabs:         set_rows(tab_id, rows)  or  set_rows(tab_id, section_id, rows) for a list tab
--- @return table patch
function M.rows_patch(norm, a, b, c)
  if norm.kind ~= "tabs" then
    local rows = a
    if a == nil or (type(a) == "string" and a ~= "loading") then
      rows = b
    end
    return { rows = rows }
  end
  local tab = u.expect_string(a, "tab")
  local body = M.body(norm, tab)
  if not body then
    fail("tab", ("no tab with id %q"):format(tab))
  end
  if body.kind == "list" then
    local section, rows = b, c
    if c == nil then
      if #body.sections ~= 1 then
        fail("section", ("tab %q has %d sections: name one (set_rows(tab, section, rows))"):format(tab, #body.sections))
      end
      section, rows = body.sections[1].id, b
    end
    local sec = specs.section(body, section)
    local patch = sec and sec.groups and { groups = rows } or { rows = rows }
    return { tabs = { [tab] = { sections = { [section] = patch } } } }
  end
  return { tabs = { [tab] = { rows = b } } }
end

--------------------------------------------------------------------------------------------
-- preview content
--------------------------------------------------------------------------------------------

local function split_lines(text)
  local out = vim.split(text, "\n", { plain = true })
  if out[#out] == "" then
    out[#out] = nil
  end
  return out
end

local function is_text_lines(v)
  if type(v) ~= "table" or (next(v) ~= nil and not vim.islist(v)) then
    return false
  end
  for _, l in ipairs(v) do
    if type(l) ~= "string" then
      return false
    end
  end
  return true
end

--- Read the head of a file for a preview. Returns lines and the filetype, or nil and a reason.
--- @param path string
--- @return string[]|nil lines
--- @return string|nil lang_or_reason
function M.read_file(path)
  local P = require "plenary.path"
  local p = P:new(vim.fn.expand(path))
  if not p:exists() or p:is_dir() then
    return nil, ("cannot read %s"):format(path)
  end
  local ok, data = pcall(function()
    return p:head(M.FILE_LINES)
  end)
  if not ok or type(data) ~= "string" then
    return nil, ("cannot read %s"):format(path)
  end
  if data:find("\0", 1, true) then
    return nil, "binary file"
  end
  local out = {}
  if data ~= "" then
    for _, l in ipairs(vim.split(data, "\n", { plain = true })) do
      out[#out + 1] = l:gsub("\r$", ""):sub(1, 2000)
    end
  end
  return out, vim.filetype.match { filename = p:absolute() }
end

--- Styled preview lines: a list of lines, each a string or a list of pieces `{ "text", "warn" }` (or
--- `{ t = "text", hl = "warn" }`); `hl` is one of the row colour names (`specs.ROW_HL`).
--- @return table[]|nil segs one list of `{ t, hl }` per line
--- @return string|nil why
function M.normalize_styled(v)
  if type(v) ~= "table" or (next(v) ~= nil and not vim.islist(v)) then
    return nil, "expected a list of lines"
  end
  local out = {}
  for i, line in ipairs(v) do
    if type(line) == "string" then
      out[i] = { { t = line } }
    elseif type(line) == "table" and vim.islist(line) then
      local segs = {}
      for j, piece in ipairs(line) do
        local text, hl = piece, nil
        if type(piece) == "table" then
          text, hl = piece.t or piece.text or piece[1], piece.hl or piece[2]
        end
        if type(text) ~= "string" then
          return nil, ("line %d piece %d: expected text"):format(i, j)
        end
        if hl ~= nil and not vim.tbl_contains(specs.ROW_HL, hl) then
          return nil,
            ("line %d piece %d: unknown token %q (use one of %s)"):format(
              i,
              j,
              tostring(hl),
              table.concat(specs.ROW_HL, ", ")
            )
        end
        segs[j] = { t = text, hl = hl }
      end
      out[i] = segs
    else
      return nil, ("line %d: expected a string or a list of pieces"):format(i)
    end
  end
  return out
end

--- What a preview callback gave, as the content the TUI shows for `row`.
--- Accepts: a string or a list of lines; `{ lines, title, lang }`; `{ file, title, lang }`;
--- `{ diff = string|lines, title }`; `{ markdown = string|lines, title }` (headings, emphasis, code, links, lists
--- coloured); `{ styled = { line|{ { "text", "warn" }, … }, … }, title }`; `nil, "message"` for an error; `false`
--- for nothing to show.
--- @param row string
--- @param value any
--- @param err any
--- @return table content
function M.content(row, value, err)
  if err ~= nil then
    return { row = row, kind = "error", message = tostring(err) }
  end
  if value == nil or value == false then
    return { row = row, kind = "empty" }
  end
  if type(value) == "string" then
    value = { lines = split_lines(value) }
  elseif is_text_lines(value) then
    value = { lines = value }
  end
  if type(value) ~= "table" then
    return {
      row = row,
      kind = "error",
      message = "the preview must be lines, a file or a diff, got " .. typename(value),
    }
  end
  local title = type(value.title) == "string" and value.title or nil
  if value.diff ~= nil then
    local lines = type(value.diff) == "string" and split_lines(value.diff) or value.diff
    if not is_text_lines(lines) then
      return { row = row, kind = "error", message = "diff: expected text or a list of lines" }
    end
    return { row = row, kind = #lines > 0 and "diff" or "empty", lines = lines, title = title, message = "No changes" }
  elseif value.markdown ~= nil then
    local lines = type(value.markdown) == "string" and split_lines(value.markdown) or value.markdown
    if not is_text_lines(lines) then
      return { row = row, kind = "error", message = "markdown: expected text or a list of lines" }
    end
    return {
      row = row,
      kind = #lines > 0 and "markdown" or "empty",
      lines = lines,
      title = title,
      message = "Nothing to show",
    }
  elseif value.styled ~= nil then
    local segs, why = M.normalize_styled(value.styled)
    if not segs then
      return { row = row, kind = "error", message = "styled: " .. why }
    end
    return {
      row = row,
      kind = #segs > 0 and "styled" or "empty",
      segs = segs,
      title = title,
      message = "Nothing to show",
    }
  elseif value.file ~= nil then
    if type(value.file) ~= "string" then
      return { row = row, kind = "error", message = "file: expected a path" }
    end
    local lines, ft = M.read_file(value.file)
    local name = title or vim.fn.fnamemodify(value.file, ":t")
    if not lines then
      return { row = row, kind = "empty", message = ft, title = name }
    end
    return {
      row = row,
      kind = #lines > 0 and "code" or "empty",
      lines = lines,
      lang = type(value.lang) == "string" and value.lang or ft,
      title = name,
      message = "Empty file",
    }
  elseif value.lines ~= nil then
    if not is_text_lines(value.lines) then
      return { row = row, kind = "error", message = "lines: expected a list of strings" }
    end
    local lang = type(value.lang) == "string" and value.lang or nil
    return {
      row = row,
      kind = #value.lines == 0 and "empty" or lang and "code" or "lines",
      lines = value.lines,
      title = title,
      lang = lang,
      message = "Nothing to show",
    }
  end
  return { row = row, kind = "empty", title = title }
end

--- The wire value of preview content.
--- @param c table from M.content
--- @return table
function M.wire_content(c)
  local out = { row = c.row, kind = c.kind, title = c.title }
  if c.kind == "lines" or c.kind == "diff" or c.kind == "code" or c.kind == "markdown" then
    out.lines = c.lines
    out.lang = c.lang
  elseif c.kind == "styled" then
    out.segs = c.segs
  else
    out.message = c.message
  end
  return out
end

--------------------------------------------------------------------------------------------
-- events
--------------------------------------------------------------------------------------------

local function report(session, what, err)
  vim.schedule(function()
    vim.notify(("opentui: %s of %q failed: %s"):format(what, session.norm.id, tostring(err)), vim.log.levels.ERROR)
  end)
end

--- What a callback gets besides the row.
--- @return table ctx
function M.context(session, body, p)
  local row, section = M.find_row(body, p.row)
  return {
    row = row,
    section = section and { id = section.id, title = section.title } or nil,
    marked = vim.deepcopy(body.marked or {}),
    query = p.query or "",
    handle = session.api,
    tab = p.tab,
  }
end

--- Run `fn(done)` where `done(...)` takes the first answer and ignores the rest; when no answer
--- comes within TIMEOUT_MS, `on_timeout()` runs once. Neither runs once the session is gone.
local function with_timeout(session, fn, on_answer, on_timeout)
  local settled = false
  local timer = assert(vim.uv.new_timer())
  local function settle()
    if settled then
      return false
    end
    settled = true
    if not timer:is_closing() then
      timer:stop()
      timer:close()
    end
    return session.state ~= "closed" and session.state ~= "closing"
  end
  timer:start(
    M.TIMEOUT_MS,
    0,
    vim.schedule_wrap(function()
      if settle() then
        on_timeout()
      end
    end)
  )
  local ok, err = pcall(fn, function(...)
    if settle() then
      on_answer(...)
    end
  end)
  if not ok then
    if settle() then
      on_answer(nil, "the callback failed: " .. tostring(err))
    end
    report(session, "callback", err)
  end
end

local function request_preview(session, body, tab, p)
  local row = M.find_row(body, p.row)
  local prefix = prefix_of(session.norm, tab)
  if not row or not body.preview then
    return
  end
  local function send(value, err)
    session:patch { { path = prefix .. "preview", value = M.wire_content(M.content(row.id, value, err)) } }
  end
  with_timeout(
    session,
    function(done)
      body.preview.on_preview(row, done)
    end,
    send,
    function()
      send(nil, "the preview timed out")
    end
  )
end

--- The children a lazy node's `on_expand` gave, as normalised nodes; raises with a path.
local function adopt_children(body, parent, children)
  local seen = {}
  each_node(body.rows, function(n)
    seen[n.id] = "rows"
  end)
  local rows = normalize_nodes(children, ("children of %q"):format(parent.id), seen, body.on_expand ~= nil)
  if rows == "loading" then
    fail(("children of %q"):format(parent.id), "expected a list of nodes")
  end
  return rows
end

local function request_expand(session, body, tab, p)
  local node = M.find_row(body, p.row)
  local prefix = prefix_of(session.norm, tab)
  if not node or not body.on_expand then
    return
  end
  local function failed(msg)
    session:patch { { path = prefix .. "children", value = { parent = node.id, error = msg } } }
  end
  with_timeout(session, function(done)
    body.on_expand(node, done)
  end, function(children, err)
    if err ~= nil then
      return failed(tostring(err))
    end
    local ok, rows = pcall(adopt_children, body, node, children or {})
    if not ok then
      return failed(tostring(rows))
    end
    node.children = rows
    node.lazy = false
    session:patch { { path = prefix .. "children", value = { parent = node.id, rows = wire_nodes(rows) } } }
  end, function()
    failed "timed out"
  end)
end

--- The key of `body` that an action comes from, when it is a `danger = true` key that must be
--- confirmed first (03-lua-api: unless it says `confirm = false`).
--- @param body table
--- @param action string
--- @return table|nil key
function M.danger_key(body, action)
  for _, k in ipairs(body.keys or {}) do
    if k.action == action and k.danger and k.confirm ~= false then
      return k
    end
  end
end

--- A name for the row an action is about, for the confirm dialog: its label, else its first
--- non-empty cell.
local function row_name(row)
  if not row then
    return nil
  end
  if row.label then
    return row.label
  end
  if row.cells then
    local ids = vim.tbl_keys(row.cells)
    table.sort(ids)
    for _, id in ipairs(ids) do
      if row.cells[id] ~= "" then
        return row.cells[id]
      end
    end
  end
  return row.id
end

--- The marked rows of a window, named for a confirm: a row's name, or its id when the row is gone.
--- @param ids string[] the marked row ids
--- @param find fun(id: string): table|nil
--- @return string[]
function M.marked_names(ids, find)
  local names = {}
  for i, id in ipairs(ids or {}) do
    names[i] = row_name(find(id)) or id
  end
  return names
end

--- The lines of a danger confirm. One row: its name. Marked rows (when the key acts on marks, which
--- is the default): how many, then every one by name (the confirm scrolls its body when they do not fit). Pure.
--- @param key table the danger key
--- @param row table|nil the cursor row
--- @param marked string[]|nil names of the marked rows
--- @return string[]
function M.confirm_lines(key, row, marked)
  local risk = ("%s: this may lose work."):format(key.desc)
  if key.marks == false or not marked or #marked == 0 then
    return { row_name(row) or "", risk }
  end
  if #marked == 1 then
    return { marked[1], risk }
  end
  local lines = { ("%d marked rows:"):format(#marked) }
  for i = 1, #marked do
    lines[#lines + 1] = "• " .. marked[i]
  end
  lines[#lines + 1] = risk
  return lines
end

--- Ask before a danger key runs: a danger `ui.confirm` titled with the key, naming the row (or every
--- marked row), default answer No. `run()` happens only on `y`.
--- @param renderer string|nil the window's renderer, so a popup window asks in popup
--- @param key table the danger key
--- @param row table|nil
--- @param run fun()
--- @param marked string[]|nil the names of the marked rows (`marked_names`)
function M.confirm_then(renderer, key, row, run, marked)
  -- rules.danger_confirm = false: a danger key acts at once (every caller reaches the question here)
  if not require("opentui.settings").asks_danger() then
    return run()
  end
  local title = key.desc:sub(1, 1):upper() .. key.desc:sub(2)
  require("opentui.ui").confirm {
    title = title,
    danger = true,
    renderer = renderer,
    lines = M.confirm_lines(key, row, marked),
    choices = { { key = "y", label = key.desc }, { key = "n", label = "keep", default = true } },
    on_choice = function(choice)
      if choice == "y" then
        run()
      end
    end,
  }
end

--- An event from the TUI of a table, tree or tabs window, or a `preview` or tab event of a list
--- (the `ready` event is the session's own).
--- @param session table
--- @param p table the event payload
local function form_event(session, body, tab_id, p)
  local dialog = require "opentui.dialog"
  local ctx = { handle = session.api, tab = tab_id }
  if p.action == "change" then
    local field
    for _, f in ipairs(body.fields) do
      if f.id == p.row then
        field = f
      end
    end
    if not field then
      error(("no field %s"):format(vim.inspect(p.row)))
    end
    local ok, res = dialog.coerce(field, p.value)
    if not ok then
      error(("field %s: %s"):format(field.id, res))
    end
    field.value = res
    if body.on_change then
      local ok2, err = pcall(body.on_change, field.id, res, ctx)
      if not ok2 then
        report(session, "on_change", err)
      end
    end
  elseif p.action == "submit" then
    local values, err = dialog.clean_values(body, p.value)
    if not values then
      error(err)
    end
    for _, f in ipairs(body.fields) do
      f.value = values[f.id]
    end
    if body.on_submit then
      local ok2, err2 = pcall(body.on_submit, values, ctx)
      if not ok2 then
        report(session, "on_submit", err2)
      end
    end
  else
    error(("unknown form action %q"):format(tostring(p.action)))
  end
end

function M.on_event(session, p)
  local norm = session.norm
  local body, tab = M.body(norm, p.tab)
  if not body then
    error(("no tab %s"):format(vim.inspect(p.tab)))
  end
  local tab_id = tab and tab.id or nil
  if p.action == "tab" then
    if not tab then
      error "tab event on a window without tabs"
    end
    norm.active = tab_id
    session:call("on_tab", tab_id, { handle = session.api, tab = tab_id })
    return
  end
  if p.action == "preview" then
    return request_preview(session, body, tab_id, p)
  end
  if body.kind == "form" then
    return form_event(session, body, tab_id, p)
  end
  if p.marked then
    body.marked = vim.deepcopy(p.marked)
  end
  if p.query ~= nil and not tab_id then
    session.query = p.query
  end
  if p.action == "expand" then
    return request_expand(session, body, tab_id, p)
  elseif p.action == "marks" then
    -- the user marked or unmarked a row (never `h:mark`, which the plugin did itself)
    if body.on_marks then
      local ok, err = pcall(body.on_marks, vim.deepcopy(body.marked or {}), M.context(session, body, p))
      if not ok then
        report(session, "on_marks", err)
      end
    end
    return
  end
  local name = p.action == "select" and "on_select" or "on_action"
  local fn = body[name]
  local action = p.action
  if name == "on_action" and action:sub(1, #M.TABS_PREFIX) == M.TABS_PREFIX then
    -- a key of the tabs window itself
    action = action:sub(#M.TABS_PREFIX + 1)
    fn = norm.on_action
  end
  if not fn then
    return
  end
  local ctx = M.context(session, body, p)
  local function run()
    local ok, err = pcall(function()
      if name == "on_select" then
        fn(ctx.row, ctx)
      else
        fn(action, ctx)
      end
    end)
    if not ok then
      report(session, name, err)
    end
  end
  local key = name == "on_action" and M.danger_key(body, p.action)
  if key then
    return M.confirm_then(
      norm.renderer,
      key,
      ctx.row,
      run,
      M.marked_names(ctx.marked, function(id)
        return (M.find_row(body, id))
      end)
    )
  end
  run()
end

--------------------------------------------------------------------------------------------
-- size
--------------------------------------------------------------------------------------------

local function wid(s)
  return vim.fn.strdisplaywidth(s or "")
end

local function estimate_body(body)
  local w, h = 24, 0
  if body.kind == "form" then
    -- the dialog's estimate counts its border (and a tab's body is drawn without one)
    local dw, dh = require("opentui.dialog").estimate(body)
    return dw - 2, dh + 1
  elseif body.kind == "list" then
    w, h = specs.estimate(body)
  elseif body.kind == "table" then
    local total, n = 4, #body.columns
    for _, c in ipairs(body.columns) do
      local cw = c.width or wid(c.title)
      if not c.width and body.rows ~= "loading" then
        for _, r in ipairs(body.rows) do
          cw = math.max(cw, wid(r.cells[c.id]))
        end
      end
      total = total + math.min(cw, c.fill and 120 or 40)
    end
    w = math.max(w, total + 2 * (n - 1) + 2)
    h = (body.rows == "loading" and 1 or math.max(1, #body.rows)) + 1 + 2
  else
    local rows = 0
    each_node(body.rows, function(n)
      rows = rows + 1
      w = math.max(w, 8 + wid(n.label) + (n.hint and wid(n.hint) + 2 or 0))
    end)
    h = math.max(1, rows) + 2
  end
  if body.preview then
    -- room for the list and the pane (the host drops a pane that does not fit): a list of three rows
    -- with a pane beside it still opens wide enough for both, and tall enough to read a diff.
    if body.preview.position == "bottom" then
      w, h = math.max(w, M.MIN_WIDTH), math.max(h + 10, 20)
    else
      w, h = math.max(w + 40, M.PREVIEW_MIN_WIDTH), math.max(h, 14)
    end
  end
  return w, h
end

--- The narrowest float worth opening: the host asks for 28 cells inside the border.
M.MIN_WIDTH = 34
--- Widest-first floor for a window with a pane on the right: list (30) + divider + pane (26), and air.
M.PREVIEW_MIN_WIDTH = 72

--- Rough size of the content in cells, for a window that fits its content.
--- @param norm table
--- @return integer width, integer height
function M.estimate(norm)
  local w, h
  if norm.kind ~= "tabs" then
    w, h = estimate_body(norm)
    -- a list's estimate counts its border, a table's and a tree's do not
    w = w + (norm.kind == "list" and 0 or 2)
  else
    w, h = 24, 0
    for _, t in ipairs(norm.tabs) do
      local tw, th = estimate_body(t.spec)
      w, h = math.max(w, tw + (t.spec.kind == "list" and 0 or 2)), math.max(h, th)
    end
    h = h + 2
    -- the strip: every title with its number
    local strip = 2
    for i, t in ipairs(norm.tabs) do
      strip = strip + #tostring(i) + 1 + wid(t.title) + 2
    end
    w = math.max(w, strip + 2)
  end
  return math.max(w, M.MIN_WIDTH), math.max(h, 8)
end

return M
