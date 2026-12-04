--- Specs for `opentui.ui.list`: validation with field-path errors, the local copy (callbacks and
--- row `data` stay in Lua), the wire form sent to the TUI (no functions, no `data`), and the
--- patch operations `handle:update` turns into messages. Pure: no windows, no processes.
---
--- Accepts popup.list_menu's shape as aliases: `groups` (= `sections`, with `items` = `rows`,
--- `mark` = `marked`, `level` = `hl`) and `header` (= `intro`).
local keys = require "opentui.keys"

local M = {}

local TOP = {
  id = true,
  title = true,
  intro = true,
  header = true,
  sections = true,
  groups = true,
  columns = true,
  keys = true,
  multi = true,
  search = true,
  on_select = true,
  on_action = true,
  on_close = true,
  on_marks = true,
  free_keys = true,
  width = true,
  height = true,
  renderer = true,
  modal = true,
  start = true,
  preview = true,
  esc = true,
  select_desc = true,
  intro_title = true,
  intro_collapsed = true,
  section_style = true,
  row_columns = true,
  label_min = true,
  max_width = true,
}
local SECTION = {
  id = true,
  title = true,
  subtitle = true,
  collapsed = true,
  rows = true,
  items = true,
  groups = true,
  hide_count = true,
}
local GROUP = { id = true, title = true, rows = true }
local INTRO_SEG = { t = true, text = true, hl = true, sep = true }
local ROW = {
  id = true,
  label = true,
  hint = true,
  hl = true,
  mode = true,
  lhs = true,
  marked = true,
  mark = true,
  disabled = true,
  data = true,
  kind = true,
  level = true,
}
local KEY = { key = true, desc = true, action = true, priority = true, danger = true, confirm = true, marks = true }

--- Row colours: the meaning tokens plus the text tokens a row may use.
M.ROW_HL =
  { "danger", "warn", "ok", "info", "dim", "key", "desc", "mode", "title", "section", "bullet", "match", "label", "fg" }
local LEVELS = { error = "danger", warn = "warn", ok = "ok", info = "info" }

local function fail(path, msg)
  error(("%s: %s"):format(path, msg), 0)
end

local function typename(v)
  if v == nil then
    return "nil"
  end
  return type(v)
end

local function expect_string(v, path, opts)
  if type(v) ~= "string" or (not (opts and opts.empty) and v == "") then
    fail(path, ("expected %sstring, got %s"):format(opts and opts.empty and "" or "non-empty ", typename(v)))
  end
  return v
end

local function optional_string(v, path)
  if v ~= nil then
    return expect_string(v, path, { empty = true })
  end
end

local function optional_bool(v, path)
  if v ~= nil and type(v) ~= "boolean" then
    fail(path, "expected boolean, got " .. typename(v))
  end
  return v
end

--- `search`: false/nil (none), true or "jump" (`/` jumps to matches, `n` `N` repeat), "filter" (`/` narrows
--- the list as you type, with a query line and a match count). Returns the on/off flag and the mode.
--- @return boolean, string|nil
local function search_field(v, path)
  if v == nil or v == false then
    return false, nil
  end
  if v == true or v == "jump" then
    return true, nil
  end
  if v == "filter" then
    return true, "filter"
  end
  fail(
    path,
    ('expected true, false, "jump" or "filter", got %s'):format(type(v) == "string" and ("%q"):format(v) or typename(v))
  )
end

local function reject_unknown(t, allowed, path)
  for k in pairs(t) do
    if not allowed[k] then
      fail(path .. "." .. tostring(k), "unknown field")
    end
  end
end

local function expect_list(v, path)
  if type(v) ~= "table" or (next(v) ~= nil and not vim.islist(v)) then
    fail(path, "expected a list, got " .. typename(v))
  end
  return v
end

--- @param r table one row as the plugin wrote it
--- @param path string
--- @param seen table<string, string> row ids seen so far (id -> path)
--- @return table
local function normalize_row(r, path, seen)
  if type(r) ~= "table" then
    fail(path, "expected a table, got " .. typename(r))
  end
  reject_unknown(r, ROW, path)
  local id = expect_string(r.id, path .. ".id")
  if seen[id] then
    fail(path .. ".id", ("duplicate row id %q (first used at %s)"):format(id, seen[id]))
  end
  seen[id] = path
  local hl = r.hl
  if hl == nil and r.level ~= nil then
    hl = LEVELS[r.level] or r.level
  end
  if hl ~= nil then
    expect_string(hl, path .. ".hl")
    if not vim.tbl_contains(M.ROW_HL, hl) then
      fail(
        path .. ".hl",
        ("unknown token %q (a highlight group name is not allowed here; use one of %s)"):format(
          hl,
          table.concat(M.ROW_HL, ", ")
        )
      )
    end
  end
  local marked = r.marked
  if marked == nil then
    marked = r.mark
  end
  return {
    id = id,
    label = expect_string(r.label, path .. ".label", { empty = true }),
    hint = optional_string(r.hint, path .. ".hint"),
    hl = hl,
    mode = optional_string(r.mode, path .. ".mode"),
    lhs = optional_string(r.lhs, path .. ".lhs"),
    marked = optional_bool(marked, path .. ".marked"),
    disabled = optional_bool(r.disabled, path .. ".disabled"),
    kind = optional_string(r.kind, path .. ".kind"),
    data = r.data,
  }
end

--- @param rows table|string a list of rows, or "loading"
--- @param path string
--- @param seen table<string, string>
--- @return table[]|string
local function normalize_rows(rows, path, seen)
  if rows == "loading" then
    return "loading"
  end
  expect_list(rows, path)
  local out = {}
  for i, r in ipairs(rows) do
    out[i] = normalize_row(r, ("%s[%d]"):format(path, i), seen)
  end
  return out
end

--- @param o { kind: string|nil, multi: boolean|nil, preview: boolean|nil, tabbed: boolean|nil }
local function normalize_key(k, path, o)
  if type(k) ~= "table" then
    fail(path, "expected a table, got " .. typename(k))
  end
  reject_unknown(k, KEY, path)
  expect_string(k.key, path .. ".key")
  if not keys.to_tui(k.key) then
    fail(path .. ".key", ("unsupported key %q (use Neovim notation: x, <Space>, <C-x>, <CR>, <Tab>)"):format(k.key))
  end
  if keys.is_reserved_in(k.key, o) then
    fail(path .. ".key", ("%q is a standard navigation key and cannot be rebound"):format(k.key))
  end
  local priority = k.priority
  if priority ~= nil and (type(priority) ~= "number" or priority < 1 or priority % 1 ~= 0) then
    fail(path .. ".priority", "expected an integer >= 1 (0 is reserved for `q close`)")
  end
  return {
    key = k.key,
    desc = expect_string(k.desc, path .. ".desc", { empty = true }),
    action = expect_string(k.action, path .. ".action"),
    priority = priority,
    danger = optional_bool(k.danger, path .. ".danger"),
    confirm = optional_bool(k.confirm, path .. ".confirm"),
    -- `marks = false`: the key acts on the cursor row even when rows are marked, so its confirm names only that row
    marks = optional_bool(k.marks, path .. ".marks"),
  }
end

local function callback(v, path)
  if v ~= nil and type(v) ~= "function" then
    fail(path, "expected function, got " .. typename(v))
  end
  return v
end

--- `esc = "close"`: Esc closes the window as `q` does (a transient picker). Default: q only.
--- @param v any
--- @param path string
--- @return "close"|nil
local function normalize_esc(v, path)
  if v == nil then
    return nil
  end
  if v ~= "close" then
    fail(path, ('expected "close", got %s'):format(vim.inspect(v)))
  end
  return v
end

--- The inline `preview = { position, size, on_preview }` of a list, table or tree.
--- @param v table|nil
--- @param path string
--- @return table|nil
local function normalize_preview(v, path)
  if v == nil then
    return nil
  end
  if type(v) ~= "table" then
    fail(path, "expected a table, got " .. typename(v))
  end
  reject_unknown(v, { position = true, size = true, on_preview = true, body_first = true }, path)
  local position = v.position == nil and "right" or v.position
  if position ~= "right" and position ~= "bottom" then
    fail(path .. ".position", ('expected "right" or "bottom", got %s'):format(vim.inspect(v.position)))
  end
  if v.size ~= nil and (type(v.size) ~= "number" or v.size < 0.2 or v.size > 0.7) then
    fail(path .. ".size", "expected a fraction between 0.2 and 0.7, got " .. vim.inspect(v.size))
  end
  if type(v.on_preview) ~= "function" then
    fail(path .. ".on_preview", "expected function, got " .. typename(v.on_preview))
  end
  -- `body_first`: the pane gives way as soon as the body would lose width (no cap), so a wide table keeps its columns
  local body_first = optional_bool(v.body_first, path .. ".body_first")
  return { position = position, size = v.size, on_preview = v.on_preview, body_first = body_first }
end

--- The wire form of a normalised preview.
function M.wire_preview(p)
  if not p then
    return nil
  end
  return { position = p.position, size = p.size, has_on_preview = true, body_first = p.body_first }
end

--- `free_keys = { "p", "g" }`: the core's own keys the plugin takes over (see keys.FREEABLE).
--- @return string[]|nil
local function normalize_free_keys(v, path)
  if v == nil then
    return nil
  end
  expect_list(v, path)
  local seen, out = {}, {}
  for i, k in ipairs(v) do
    if not vim.tbl_contains(keys.FREEABLE, k) then
      fail(
        ("%s[%d]"):format(path, i),
        ("expected one of %s, got %s"):format(table.concat(keys.FREEABLE, ", "), vim.inspect(k))
      )
    end
    if not seen[k] then
      seen[k] = true
      out[#out + 1] = k
    end
  end
  return #out > 0 and out or nil
end

--- One piece of a styled intro line: `{ "text", "key" }`, `{ "·", nil, true }` (a break point) or
--- `{ t = "text", hl = "key", sep = true }`.
--- @return table seg `{ t, hl, sep }`
local function normalize_seg(seg, path)
  if type(seg) ~= "table" then
    fail(path, "expected a table, got " .. typename(seg))
  end
  local t, hl, sep = seg.t or seg.text or seg[1], seg.hl or seg[2], seg.sep or seg[3]
  local named = seg.t ~= nil or seg.text ~= nil
  if named then
    reject_unknown(seg, INTRO_SEG, path)
  end
  expect_string(t, path .. (named and ".t" or "[1]"), { empty = true })
  if hl ~= nil then
    expect_string(hl, path .. (named and ".hl" or "[2]"))
    if not vim.tbl_contains(M.ROW_HL, hl) then
      fail(
        path .. (named and ".hl" or "[2]"),
        ("unknown token %q (use one of %s)"):format(hl, table.concat(M.ROW_HL, ", "))
      )
    end
  end
  optional_bool(sep, path .. (named and ".sep" or "[3]"))
  return { t = t, hl = hl, sep = sep or nil }
end

--- An intro line: a string, `{ text = "…" }` (popup.list_menu's header), or styled segments that wrap
--- at their separators: `{ segs = { { "text", "key" }, { " · ", nil, true }, … }, hang = 10 }`.
local function normalize_intro_line(line, path)
  if type(line) == "table" and type(line.text) == "string" then
    return line.text
  end
  if type(line) == "table" and line.segs ~= nil then
    reject_unknown(line, { segs = true, hang = true }, path)
    expect_list(line.segs, path .. ".segs")
    local segs = {}
    for j, seg in ipairs(line.segs) do
      segs[j] = normalize_seg(seg, ("%s.segs[%d]"):format(path, j))
    end
    if line.hang ~= nil and (type(line.hang) ~= "number" or line.hang < 0 or line.hang % 1 ~= 0) then
      fail(path .. ".hang", "expected a whole number of cells >= 0, got " .. vim.inspect(line.hang))
    end
    return { segs = segs, hang = line.hang }
  end
  return expect_string(line, path, { empty = true })
end

--- `row_columns = { mode = 5, lhs_max = 22 }`
local function normalize_row_columns(v, path)
  if v == nil then
    return nil
  end
  if type(v) ~= "table" then
    fail(path, "expected a table, got " .. typename(v))
  end
  reject_unknown(v, { mode = true, lhs_max = true }, path)
  for _, k in ipairs { "mode", "lhs_max" } do
    if v[k] ~= nil and (type(v[k]) ~= "number" or v[k] < 1 or v[k] % 1 ~= 0) then
      fail(path .. "." .. k, "expected a whole number of cells >= 1, got " .. vim.inspect(v[k]))
    end
  end
  return { mode = v.mode, lhs_max = v.lhs_max }
end

--- A section's groups: titled runs of its rows. Returns the groups (rows shared with the flat list) and the flat rows.
local function normalize_groups(groups, path, seen_rows)
  expect_list(groups, path)
  local out, flat, seen = {}, {}, {}
  for j, g in ipairs(groups) do
    local gp = ("%s[%d]"):format(path, j)
    if type(g) ~= "table" then
      fail(gp, "expected a table, got " .. typename(g))
    end
    reject_unknown(g, GROUP, gp)
    local id = expect_string(g.id, gp .. ".id")
    if seen[id] then
      fail(gp .. ".id", ("duplicate group id %q"):format(id))
    end
    seen[id] = true
    if g.rows == nil then
      fail(gp .. ".rows", "expected a list, got nil")
    end
    local rows = normalize_rows(g.rows, gp .. ".rows", seen_rows)
    if rows == "loading" then
      fail(gp .. ".rows", 'a group takes a list of rows, not "loading"')
    end
    out[j] = { id = id, title = optional_string(g.title, gp .. ".title"), rows = rows }
    vim.list_extend(flat, rows)
  end
  return out, flat
end

--- Validate a list spec and return the normalised local copy. Raises with the field path
--- (`sections[2].rows[5].id: expected non-empty string, got nil`).
--- @param spec table
--- @return table norm
function M.normalize(spec, opts)
  opts = opts or {}
  if type(spec) ~= "table" then
    fail("spec", "expected a table, got " .. typename(spec))
  end
  reject_unknown(spec, TOP, "spec")
  local norm = {
    id = expect_string(spec.id == nil and opts.default_id or spec.id, "id"),
    title = optional_string(spec.title, "title"),
    columns = spec.columns == nil and "auto" or spec.columns,
    multi = optional_bool(spec.multi, "multi") or false,
    modal = optional_bool(spec.modal, "modal"),
    renderer = spec.renderer == nil and "auto" or spec.renderer,
    on_select = callback(spec.on_select, "on_select"),
    on_action = callback(spec.on_action, "on_action"),
    on_close = callback(spec.on_close, "on_close"),
    on_marks = callback(spec.on_marks, "on_marks"),
  }
  norm.kind = "list"
  norm.search, norm.search_mode = search_field(spec.search, "search")
  norm.free_keys = normalize_free_keys(spec.free_keys, "free_keys")
  norm.esc = normalize_esc(spec.esc, "esc")
  norm.select_desc = spec.select_desc ~= nil and expect_string(spec.select_desc, "select_desc") or nil
  norm.intro_title = optional_string(spec.intro_title, "intro_title")
  norm.intro_collapsed = optional_bool(spec.intro_collapsed, "intro_collapsed")
  if spec.section_style ~= nil and spec.section_style ~= "block" and spec.section_style ~= "inline" then
    fail("section_style", ('expected "block" or "inline", got %s'):format(vim.inspect(spec.section_style)))
  end
  norm.section_style = spec.section_style
  norm.row_columns = normalize_row_columns(spec.row_columns, "row_columns")
  for _, f in ipairs { "label_min", "max_width" } do
    local v = spec[f]
    if v ~= nil and (type(v) ~= "number" or v < 1 or v % 1 ~= 0) then
      fail(f, "expected a whole number of cells >= 1, got " .. vim.inspect(v))
    end
    norm[f] = v
  end
  norm.preview = normalize_preview(spec.preview, "preview")
  if not (norm.columns == "auto" or norm.columns == 1 or norm.columns == 2) then
    fail("columns", ('expected "auto", 1 or 2, got %s'):format(vim.inspect(norm.columns)))
  end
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

  local intro = spec.intro
  if intro == nil then
    intro = spec.header
  end
  if intro ~= nil then
    expect_list(intro, spec.intro ~= nil and "intro" or "header")
    norm.intro = {}
    for i, line in ipairs(intro) do
      local p = ("%s[%d]"):format(spec.intro ~= nil and "intro" or "header", i)
      norm.intro[i] = normalize_intro_line(line, p)
    end
  end

  local sections = spec.sections
  local sections_name = "sections"
  if sections == nil then
    sections, sections_name = spec.groups, "groups"
  end
  expect_list(sections, sections_name)
  norm.sections = {}
  local seen_rows, seen_sections = {}, {}
  for i, s in ipairs(sections) do
    local path = ("%s[%d]"):format(sections_name, i)
    if type(s) ~= "table" then
      fail(path, "expected a table, got " .. typename(s))
    end
    reject_unknown(s, SECTION, path)
    local id = s.id
    if id == nil and sections_name == "groups" then
      id = "group" .. i
    end
    expect_string(id, path .. ".id")
    if seen_sections[id] then
      fail(path .. ".id", ("duplicate section id %q"):format(id))
    end
    seen_sections[id] = true
    local rows = s.rows
    if rows == nil then
      rows = s.items
    end
    local groups
    if s.groups ~= nil then
      if rows ~= nil then
        fail(path .. ".groups", "a section has rows or groups, not both")
      end
      groups, rows = normalize_groups(s.groups, path .. ".groups", seen_rows)
    elseif rows == nil then
      fail(path .. ".rows", 'expected a list or "loading", got nil')
    else
      rows = normalize_rows(rows, path .. (s.rows == nil and ".items" or ".rows"), seen_rows)
    end
    norm.sections[i] = {
      id = id,
      title = expect_string(s.title, path .. ".title", { empty = true }),
      subtitle = optional_string(s.subtitle, path .. ".subtitle"),
      collapsed = optional_bool(s.collapsed, path .. ".collapsed"),
      hide_count = optional_bool(s.hide_count, path .. ".hide_count"),
      rows = rows,
      groups = groups,
    }
  end

  norm.keys = {}
  if spec.keys ~= nil then
    expect_list(spec.keys, "keys")
    for i, k in ipairs(spec.keys) do
      norm.keys[i] = normalize_key(k, ("keys[%d]"):format(i), {
        kind = "list",
        multi = norm.multi,
        preview = norm.preview ~= nil,
        tabbed = opts.tabbed,
        free = norm.free_keys,
      })
    end
  end
  if spec.start ~= nil then
    expect_string(spec.start, "start")
    if not M.find_row(norm, spec.start) then
      fail("start", ("no row with id %q"):format(spec.start))
    end
    norm.start = spec.start
  end
  return norm
end

--- Like normalize, but returns `nil, err` instead of raising.
--- @return table|nil norm
--- @return string|nil err
function M.check(spec)
  local ok, res = pcall(M.normalize, spec)
  if ok then
    return res
  end
  return nil, tostring(res)
end

local function wire_row(r)
  return {
    id = r.id,
    label = r.label,
    hint = r.hint,
    hl = r.hl,
    mode = r.mode,
    lhs = r.lhs,
    marked = r.marked,
    disabled = r.disabled,
    kind = r.kind,
  }
end

--- @param rows table[]|string
--- @return table[]|string
function M.wire_rows(rows)
  if rows == "loading" then
    return rows
  end
  local out = {}
  for i, r in ipairs(rows) do
    out[i] = wire_row(r)
  end
  return out
end

--- The groups as the TUI gets them: titles and how many rows each takes, in order.
--- @param groups table[]
--- @return table[]
function M.wire_groups(groups)
  local out = {}
  for i, g in ipairs(groups) do
    out[i] = { id = g.id, title = g.title, count = #g.rows }
  end
  return out
end

--- The `spec` of the `mount` message: no functions, no `data`.
--- @param norm table
--- @return table
function M.wire(norm)
  local sections = {}
  for i, s in ipairs(norm.sections) do
    sections[i] = {
      id = s.id,
      title = s.title,
      subtitle = s.subtitle,
      collapsed = s.collapsed,
      hide_count = s.hide_count,
      rows = M.wire_rows(s.rows),
    }
    if s.groups then
      sections[i].groups = M.wire_groups(s.groups)
    end
  end
  local ks = {}
  for i, k in ipairs(norm.keys) do
    ks[i] = { key = k.key, desc = k.desc, action = k.action, priority = k.priority, danger = k.danger }
  end
  return {
    kind = "list",
    id = norm.id,
    title = norm.title,
    intro = norm.intro,
    intro_title = norm.intro_title,
    intro_collapsed = norm.intro_collapsed,
    section_style = norm.section_style,
    row_columns = norm.row_columns,
    label_min = norm.label_min,
    max_width = norm.max_width,
    columns = norm.columns,
    multi = norm.multi,
    search = norm.search,
    search_mode = norm.search_mode,
    free_keys = norm.free_keys,
    sections = sections,
    keys = ks,
    start = norm.start,
    esc = norm.esc,
    select_desc = norm.select_desc,
    preview = M.wire_preview(norm.preview),
    has_on_select = norm.on_select ~= nil,
    has_on_action = norm.on_action ~= nil,
    has_on_close = norm.on_close ~= nil,
  }
end

--- The section with `id`, and its index.
--- @return table|nil, integer|nil
function M.section(norm, id)
  for i, s in ipairs(norm.sections) do
    if s.id == id then
      return s, i
    end
  end
end

--- The row with `id` anywhere in the list, and its section.
--- @return table|nil row, table|nil section
function M.find_row(norm, id)
  for _, s in ipairs(norm.sections) do
    if s.rows ~= "loading" then
      for _, r in ipairs(s.rows) do
        if r.id == id then
          return r, s
        end
      end
    end
  end
end

--- Replace one section's rows in the local copy and return the patch op. Raises with the path.
--- @param norm table
--- @param section_id string
--- @param rows table|string
--- @return table op
function M.set_rows(norm, section_id, rows)
  local sec = M.section(norm, section_id)
  if not sec then
    fail("sections." .. tostring(section_id), "no such section")
  end
  if sec.groups then
    fail("sections." .. section_id, "this section has groups: send `groups` (titled runs of rows) instead of `rows`")
  end
  -- Ids must stay unique across the other sections.
  local seen = {}
  for _, s in ipairs(norm.sections) do
    if s ~= sec and s.rows ~= "loading" then
      for _, r in ipairs(s.rows) do
        seen[r.id] = "sections." .. s.id
      end
    end
  end
  local new = normalize_rows(rows, "sections." .. section_id .. ".rows", seen)
  sec.rows = new
  return { path = ("sections.%s.rows"):format(section_id), value = M.wire_rows(new) }
end

--- Replace a grouped section's groups in the local copy and return the patch op. Raises with the path.
--- @param norm table
--- @param section_id string
--- @param groups table[]
--- @return table op
function M.set_groups(norm, section_id, groups)
  local sec = M.section(norm, section_id)
  if not sec then
    fail("sections." .. tostring(section_id), "no such section")
  end
  if not sec.groups then
    fail("sections." .. section_id, "this section has plain rows: send `rows` instead of `groups`")
  end
  local seen = {}
  for _, s in ipairs(norm.sections) do
    if s ~= sec and s.rows ~= "loading" then
      for _, r in ipairs(s.rows) do
        seen[r.id] = "sections." .. s.id
      end
    end
  end
  local new, flat = normalize_groups(groups, "sections." .. section_id .. ".groups", seen)
  sec.groups, sec.rows = new, flat
  return {
    path = ("sections.%s.groups"):format(section_id),
    value = { rows = M.wire_rows(flat), groups = M.wire_groups(new) },
  }
end

--- Marks in the local copy are the ids the TUI reported; `handle:mark` replaces them.
--- @param norm table
--- @param ids string[]
--- @return table op
function M.set_marks(norm, ids)
  expect_list(ids, "marks")
  for i, id in ipairs(ids) do
    expect_string(id, ("marks[%d]"):format(i))
  end
  norm.marked = vim.deepcopy(ids)
  return { path = "marks", value = vim.deepcopy(ids) }
end

--- Ops for `handle:update({ title = , marks = , sections = { [id] = { rows = } } })`, applied to
--- the local copy. Raises on a bad patch before changing anything it can check first.
--- @param norm table
--- @param patch table
--- @return table[] ops
function M.patch_ops(norm, patch)
  if type(patch) ~= "table" then
    fail("patch", "expected a table, got " .. typename(patch))
  end
  reject_unknown(patch, { title = true, marks = true, sections = true, cursor = true }, "patch")
  local ops = {}
  if patch.title ~= nil then
    norm.title = expect_string(patch.title, "patch.title", { empty = true })
    ops[#ops + 1] = { path = "title", value = norm.title }
  end
  if patch.sections ~= nil then
    if type(patch.sections) ~= "table" then
      fail("patch.sections", "expected a table keyed by section id")
    end
    local ids = vim.tbl_keys(patch.sections)
    table.sort(ids)
    for _, id in ipairs(ids) do
      local sp = patch.sections[id]
      if type(sp) ~= "table" or (sp.rows == nil and sp.groups == nil) then
        fail("patch.sections." .. id, "expected { rows = ... } (or { groups = ... } for a grouped section)")
      end
      if sp.groups ~= nil then
        ops[#ops + 1] = M.set_groups(norm, id, sp.groups)
      else
        ops[#ops + 1] = M.set_rows(norm, id, sp.rows)
      end
    end
  end
  if patch.marks ~= nil then
    ops[#ops + 1] = M.set_marks(norm, patch.marks)
  end
  if patch.cursor ~= nil then
    expect_string(patch.cursor, "patch.cursor")
    if not M.find_row(norm, patch.cursor) then
      fail("patch.cursor", ("no row with id %q"):format(patch.cursor))
    end
    ops[#ops + 1] = { path = "cursor", value = patch.cursor }
  end
  return ops
end

--- Rough size of the content in cells, for a window that fits its content.
--- @param norm table
--- @return integer width, integer height
function M.estimate(norm, opts)
  local layout = require "opentui.list_layout"
  if layout.applies(norm) then
    return layout.estimate(norm, opts)
  end
  local w, h = 24, 0
  local function wid(s)
    return vim.fn.strdisplaywidth(s or "")
  end
  if norm.intro and #norm.intro > 0 then
    h = h + 2 + #norm.intro
    for _, l in ipairs(norm.intro) do
      w = math.max(w, wid(require("opentui.list_layout").plain(l)) + 2)
    end
  end
  for _, s in ipairs(norm.sections) do
    h = h + 2
    w = math.max(w, wid(s.title) + 10)
    if s.rows == "loading" then
      h = h + 1
    elseif #s.rows == 0 then
      h = h + 1
    else
      h = h + #s.rows
      local mode, lhs, label, hint = 0, 0, 0, 0
      for _, r in ipairs(s.rows) do
        mode, lhs = math.max(mode, wid(r.mode)), math.max(lhs, wid(r.lhs))
        label, hint = math.max(label, wid(r.label)), math.max(hint, wid(r.hint))
      end
      w = math.max(
        w,
        4 + (mode > 0 and mode + 1 or 0) + (lhs > 0 and lhs + 2 or 0) + label + (hint > 0 and hint + 2 or 0)
      )
    end
  end
  return w + 2, h + 2
end

--- The validation helpers, for the specs of the other window kinds (opentui.dialog).
M.util = {
  normalize_intro_line = normalize_intro_line,
  normalize_free_keys = normalize_free_keys,
  normalize_key = normalize_key,
  normalize_esc = normalize_esc,
  normalize_preview = normalize_preview,
  fail = fail,
  typename = typename,
  expect_string = expect_string,
  optional_string = optional_string,
  optional_bool = optional_bool,
  reject_unknown = reject_unknown,
  expect_list = expect_list,
  callback = callback,
}

return M
