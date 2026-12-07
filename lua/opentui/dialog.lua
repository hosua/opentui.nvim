--- Specs and event handling for the small dialogs: `ui.confirm`, `ui.input`, `ui.form`. The same
--- split as opentui.spec has for lists: validation with field-path errors, a local copy that keeps
--- the callbacks, the wire form (no functions), and what each event from the TUI does. Pure but for
--- `on_event`, which calls the plugin's callbacks and answers the TUI through the session.
local specs = require "opentui.spec"
local keys = require "opentui.keys"
local levels = require "opentui.levels"
local modal_keys = require "opentui.modal_keys"
local history = require "opentui.history"

local u = specs.util
local fail = u.fail

local M = {}

M.KINDS = { "confirm", "input", "form" }

local COMMON = {
  id = true,
  title = true,
  width = true,
  height = true,
  renderer = true,
  modal = true,
  on_close = true,
  keys = true,
  on_action = true,
}

--- Keys a confirm dialog owns for itself; a choice cannot take them. `q` is free: a choice bound to
--- it wins over cancel.
local CONFIRM_RESERVED = { "j", "k", "<CR>", "<Esc>", "<Down>", "<Up>" }

local FIELD_TYPES = { "text", "toggle", "choice", "number" }

local counter = 0

local function typename(v)
  return u.typename(v)
end

local function is_number(v)
  return type(v) == "number" and v == v and v ~= math.huge and v ~= -math.huge
end

local function expect_number(v, path)
  if not is_number(v) then
    fail(path, "expected a number, got " .. typename(v))
  end
  return v
end

local function reserved(key)
  local name = keys.to_tui(key)
  for _, r in ipairs(CONFIRM_RESERVED) do
    if r == key or (name and keys.to_tui(r) == name) then
      return true
    end
  end
  return false
end

local function normalize_confirm(norm, spec)
  -- `level` picks the title's colour and glyph; `danger = true` is `level = "danger"`
  norm.level = levels.check(spec.level, "level")
  -- `fold_case`: a capital answers as its lowercase choice (caps lock, a held Shift) unless a choice
  -- has that capital itself. ui.confirm.yn and ync turn it on.
  norm.fold_case = u.optional_bool(spec.fold_case, "fold_case") or false
  norm.danger = u.optional_bool(spec.danger, "danger") or false
  if norm.danger then
    if norm.level ~= nil and norm.level ~= "danger" then
      fail("danger", ('danger = true is level = "danger", and level is %q'):format(norm.level))
    end
    norm.level = "danger"
  elseif norm.level == "danger" then
    norm.danger = true
  end
  norm.lines = {}
  if spec.lines ~= nil then
    u.expect_list(spec.lines, "lines")
    for i, l in ipairs(spec.lines) do
      norm.lines[i] = u.expect_string(l, ("lines[%d]"):format(i), { empty = true })
    end
  end
  if spec.choices == nil then
    fail("choices", "expected a non-empty list, got nil")
  end
  u.expect_list(spec.choices, "choices")
  if #spec.choices == 0 then
    fail("choices", "expected a non-empty list, got an empty one")
  end
  norm.choices = {}
  local seen, default_at = {}, nil
  for i, c in ipairs(spec.choices) do
    local path = ("choices[%d]"):format(i)
    if type(c) ~= "table" then
      fail(path, "expected a table, got " .. typename(c))
    end
    u.reject_unknown(c, { key = true, label = true, default = true, danger = true }, path)
    u.expect_string(c.key, path .. ".key")
    local name = keys.to_tui(c.key)
    if not name then
      fail(path .. ".key", ("unsupported key %q (use Neovim notation: y, <Space>, <C-x>)"):format(c.key))
    end
    if reserved(c.key) then
      fail(path .. ".key", ("%q moves or cancels the dialog and cannot answer it"):format(c.key))
    end
    if seen[name] then
      fail(path .. ".key", ("duplicate key %q (first used at %s)"):format(c.key, seen[name]))
    end
    seen[name] = path
    local default = u.optional_bool(c.default, path .. ".default")
    if default then
      if default_at then
        fail(path .. ".default", ("only one choice may be the default (choices[%d] already is)"):format(default_at))
      end
      default_at = i
    end
    norm.choices[i] = {
      key = c.key,
      label = u.expect_string(c.label, path .. ".label"),
      default = default,
      danger = u.optional_bool(c.danger, path .. ".danger"),
    }
  end
  norm.on_choice = u.callback(spec.on_choice, "on_choice")
end

local function normalize_input(norm, spec)
  norm.prompt = u.optional_string(spec.prompt, "prompt")
  norm.default = u.optional_string(spec.default, "default")
  if norm.default and norm.default:find "\n" then
    fail("default", "expected one line of text")
  end
  norm.secret = u.optional_bool(spec.secret, "secret") or false
  norm.validate = u.callback(spec.validate, "validate")
  norm.complete = u.callback(spec.complete, "complete")
  if norm.secret and norm.complete then
    fail("complete", "a secret is never completed")
  end
  norm.on_submit = u.callback(spec.on_submit, "on_submit")
  -- `history = "id"`: saved per id, and a submit adds to it. `history = { "a", "b" }`: newest first, not saved.
  local h = spec.history
  if h ~= nil then
    if norm.secret then
      fail("history", "a secret is never kept in a history")
    end
    if type(h) == "string" then
      local _, err = history.path(h)
      if err then
        fail("history", err)
      end
      norm.history_id = h
      norm.history = history.load(h)
    elseif type(h) == "table" then
      norm.history = history.clean(h)
    else
      fail("history", "expected an id or a list of strings, got " .. typename(h))
    end
  end
end

local function normalize_field(f, path, seen)
  if type(f) ~= "table" then
    fail(path, "expected a table, got " .. typename(f))
  end
  u.reject_unknown(
    f,
    { id = true, label = true, type = true, value = true, choices = true, hint = true, min = true, max = true },
    path
  )
  local id = u.expect_string(f.id, path .. ".id")
  if seen[id] then
    fail(path .. ".id", ("duplicate field id %q (first used at %s)"):format(id, seen[id]))
  end
  seen[id] = path
  local ftype = f.type == nil and "text" or f.type
  if not vim.tbl_contains(FIELD_TYPES, ftype) then
    fail(path .. ".type", ("expected one of %s, got %s"):format(table.concat(FIELD_TYPES, ", "), vim.inspect(f.type)))
  end
  local out = {
    id = id,
    label = u.expect_string(f.label, path .. ".label"),
    type = ftype,
    hint = u.optional_string(f.hint, path .. ".hint"),
  }
  if ftype ~= "choice" and f.choices ~= nil then
    fail(path .. ".choices", "only for type choice")
  end
  if ftype ~= "number" then
    for _, k in ipairs { "min", "max" } do
      if f[k] ~= nil then
        fail(path .. "." .. k, "only for type number")
      end
    end
  end
  if ftype == "text" then
    out.value = f.value ~= nil and u.expect_string(f.value, path .. ".value", { empty = true }) or ""
  elseif ftype == "toggle" then
    out.value = u.optional_bool(f.value, path .. ".value") or false
  elseif ftype == "choice" then
    if f.choices == nil then
      fail(path .. ".choices", "expected a non-empty list of strings, got nil")
    end
    u.expect_list(f.choices, path .. ".choices")
    if #f.choices == 0 then
      fail(path .. ".choices", "expected a non-empty list of strings, got an empty one")
    end
    out.choices = {}
    for i, c in ipairs(f.choices) do
      out.choices[i] = u.expect_string(c, ("%s.choices[%d]"):format(path, i))
    end
    if f.value ~= nil then
      u.expect_string(f.value, path .. ".value")
      if not vim.tbl_contains(out.choices, f.value) then
        fail(path .. ".value", ("%q is not one of the choices"):format(f.value))
      end
      out.value = f.value
    else
      out.value = out.choices[1]
    end
  else
    if f.min ~= nil then
      out.min = expect_number(f.min, path .. ".min")
    end
    if f.max ~= nil then
      out.max = expect_number(f.max, path .. ".max")
    end
    if out.min and out.max and out.min > out.max then
      fail(path .. ".max", ("below min (%s < %s)"):format(out.max, out.min))
    end
    local v = f.value == nil and 0 or expect_number(f.value, path .. ".value")
    if (out.min and v < out.min) or (out.max and v > out.max) then
      -- A default of 0 may sit outside the range the author gave; the nearest end is the honest start.
      if f.value ~= nil then
        fail(path .. ".value", ("%s is outside min/max"):format(v))
      end
      v = math.max(out.min or v, math.min(out.max or v, v))
    end
    out.value = v
  end
  return out
end

local function normalize_form(norm, spec)
  if spec.fields == nil then
    fail("fields", "expected a non-empty list, got nil")
  end
  u.expect_list(spec.fields, "fields")
  if #spec.fields == 0 then
    fail("fields", "expected a non-empty list, got an empty one")
  end
  norm.fields = {}
  local seen = {}
  for i, f in ipairs(spec.fields) do
    norm.fields[i] = normalize_field(f, ("fields[%d]"):format(i), seen)
  end
  norm.on_change = u.callback(spec.on_change, "on_change")
  norm.on_submit = u.callback(spec.on_submit, "on_submit")
end

local KINDS = {
  confirm = {
    fields = { danger = true, level = true, lines = true, choices = true, on_choice = true, fold_case = true },
    fill = normalize_confirm,
  },
  input = {
    fields = {
      prompt = true,
      default = true,
      secret = true,
      validate = true,
      complete = true,
      on_submit = true,
      history = true,
    },
    fill = normalize_input,
  },
  form = { fields = { fields = true, on_change = true, on_submit = true }, fill = normalize_form },
}

--- Validate a dialog spec and return the normalised local copy. Raises with the field path.
--- @param kind "confirm"|"input"|"form"
--- @param spec table
--- @return table norm
function M.normalize(kind, spec)
  local k = assert(KINDS[kind], "unknown dialog kind " .. tostring(kind))
  if type(spec) ~= "table" then
    fail("spec", "expected a table, got " .. typename(spec))
  end
  u.reject_unknown(spec, vim.tbl_extend("force", COMMON, k.fields), "spec")
  local id = spec.id
  if id == nil then
    -- A dialog without an id is its own window: two of them never replace each other.
    counter = counter + 1
    id = ("opentui.%s#%d"):format(kind, counter)
  end
  local norm = {
    kind = kind,
    id = u.expect_string(id, "id"),
    title = u.optional_string(spec.title, "title"),
    modal = u.optional_bool(spec.modal, "modal"),
    renderer = spec.renderer == nil and "auto" or spec.renderer,
    on_close = u.callback(spec.on_close, "on_close"),
  }
  if not vim.tbl_contains({ "auto", "opentui", "popup" }, norm.renderer) then
    fail("renderer", ('expected "auto", "opentui" or "popup", got %s'):format(vim.inspect(norm.renderer)))
  end
  for _, dim in ipairs { "width", "height" } do
    local v = spec[dim]
    if v ~= nil then
      if not is_number(v) or v <= 0 then
        fail(dim, "expected a number > 0, got " .. vim.inspect(v))
      end
      norm[dim] = v
    end
  end
  k.fill(norm, spec)
  -- the same `keys` table on every kind; a confirm's choices already own their keys
  local taken = {}
  for _, c in ipairs(norm.choices or {}) do
    taken[keys.to_tui(c.key)] = ("the choice %q"):format(c.label)
  end
  norm.keys = modal_keys.normalize(spec.keys, "keys", { kind = kind, taken = taken })
  norm.on_action = u.callback(spec.on_action, "on_action")
  if norm.on_action and #norm.keys == 0 then
    fail("on_action", "only with keys")
  end
  return norm
end

--- Like normalize, but returns `nil, err` instead of raising.
function M.check(kind, spec)
  local ok, res = pcall(M.normalize, kind, spec)
  if ok then
    return res
  end
  return nil, tostring(res)
end

--- The `spec` of the `mount` message: no functions.
--- @param norm table
--- @return table
function M.wire(norm)
  local base = { kind = norm.kind, id = norm.id, title = norm.title, keys = modal_keys.wire(norm.keys) }
  base.has_on_action = norm.on_action ~= nil or nil
  if norm.kind == "confirm" then
    base.danger = norm.danger
    base.level = norm.level
    base.fold_case = norm.fold_case or nil
    -- An empty list would cross the wire as an empty map, so it is left out.
    base.lines = #norm.lines > 0 and norm.lines or nil
    base.choices = vim.deepcopy(norm.choices)
    base.has_on_choice = norm.on_choice ~= nil
  elseif norm.kind == "input" then
    base.prompt = norm.prompt
    base.default = norm.default
    base.secret = norm.secret
    base.has_validate = norm.validate ~= nil
    base.has_complete = norm.complete ~= nil
    base.has_on_submit = norm.on_submit ~= nil
    -- An empty list would cross the wire as an empty map, so it is left out.
    base.history = norm.history and #norm.history > 0 and norm.history or nil
  else
    base.fields = vim.deepcopy(norm.fields)
    base.has_on_change = norm.on_change ~= nil
    base.has_on_submit = norm.on_submit ~= nil
  end
  return base
end

--- Rough size of the content in cells, for a window that fits its content.
--- @param norm table
--- @return integer width, integer height
function M.estimate(norm)
  local function wid(s)
    return vim.fn.strdisplaywidth(s or "")
  end
  local w, h = wid(levels.titled(norm.title, norm.level)) + 6, 0
  if norm.kind == "confirm" then
    w = math.max(w, 34)
    for _, l in ipairs(norm.lines) do
      w = math.max(w, wid(l) + 4)
    end
    for _, c in ipairs(norm.choices) do
      w = math.max(w, wid(c.label) + 10)
    end
    h = 1 + #norm.lines + (#norm.lines > 0 and 1 or 0) + #norm.choices
  elseif norm.kind == "input" then
    w = math.max(w, 44, wid(norm.prompt) + 4, wid(norm.default) + 12)
    h = 3 + (norm.prompt and 1 or 0)
  else
    local label = 0
    for _, f in ipairs(norm.fields) do
      label = math.max(label, wid(f.label))
    end
    w = math.max(w, 40)
    for _, f in ipairs(norm.fields) do
      local value = wid(tostring(f.value)) + 6
      if f.type == "choice" then
        value = 4
        for _, c in ipairs(f.choices) do
          value = math.max(value, wid(c) + 4)
        end
      end
      w = math.max(w, 6 + label + 2 + math.max(value, 12) + (f.hint and wid(f.hint) + 2 or 0))
    end
    h = #norm.fields + 1
  end
  return w + 2, h
end

local function report(session, what, err)
  vim.schedule(function()
    vim.notify(("opentui: %s of %q failed: %s"):format(what, session.norm.id, tostring(err)), vim.log.levels.ERROR)
  end)
end

--- The dialog ended without an answer (Esc, q, replaced, the process died): a confirm answers
--- `on_choice(nil)` and an input `on_submit(nil)`, as popup.confirm and vim.ui.input do, so a
--- caller waiting for the answer never waits for ever. A form only runs `on_close`. Once only.
--- @param holder table a session, or anything with `norm` and `answered`
function M.cancel(holder)
  local norm = holder.norm
  if holder.answered or (norm.kind or "list") == "list" then
    return
  end
  holder.answered = true
  local name = norm.kind == "confirm" and "on_choice" or norm.kind == "input" and "on_submit" or nil
  local fn = name and norm[name]
  if fn then
    local ok, err = pcall(fn, nil)
    if not ok then
      report(holder, name, err)
    end
  end
end

--- Whether a choice is drawn (and, in the popup, coloured) as danger: its own flag when it has
--- one; in a danger dialog with no flags at all, every choice that is not the default. The same
--- rule as `isDanger` in ts/src/lib/ui/confirm/model.ts.
--- @param norm table a confirm
--- @param c table one of its choices
--- @return boolean
function M.is_danger(norm, c)
  if c.danger ~= nil then
    return c.danger
  end
  if not norm.danger then
    return false
  end
  for _, x in ipairs(norm.choices) do
    if x.danger ~= nil then
      return false
    end
  end
  return not c.default
end

--- @param value any
--- @param f table normalised field
--- @return boolean ok, any value_or_error
local function coerce(f, value)
  if f.type == "toggle" then
    if type(value) ~= "boolean" then
      return false, "expected a boolean"
    end
  elseif f.type == "choice" then
    if not vim.tbl_contains(f.choices, value) then
      return false, ("%s is not one of the choices"):format(vim.inspect(value))
    end
  elseif f.type == "number" then
    if not is_number(value) then
      return false, "expected a number"
    end
    if (f.min and value < f.min) or (f.max and value > f.max) then
      return false, ("%s is outside %s..%s"):format(value, f.min or "-inf", f.max or "inf")
    end
  elseif type(value) ~= "string" then
    return false, "expected a string"
  end
  return true, value
end

M.coerce = coerce

--- The values a submit carries, checked against the fields: every field present, each of its type.
--- @param norm table
--- @param values table
--- @return table|nil values, string|nil err
function M.clean_values(norm, values)
  if type(values) ~= "table" then
    return nil, "values: expected a table"
  end
  local out = {}
  for _, f in ipairs(norm.fields) do
    local v = values[f.id]
    if v == nil then
      return nil, ("values.%s: missing"):format(f.id)
    end
    local ok, res = coerce(f, v)
    if not ok then
      return nil, ("values.%s: %s"):format(f.id, res)
    end
    out[f.id] = res
  end
  return out
end

--- The ops of `handle:update(patch)` for a dialog: `{ title = }`, and for a form `{ values = { id = v } }`.
--- Applied to the local copy. Raises on a bad patch.
--- @param norm table
--- @param patch table
--- @return table[] ops
function M.patch_ops(norm, patch)
  if type(patch) ~= "table" then
    fail("patch", "expected a table, got " .. typename(patch))
  end
  u.reject_unknown(patch, { title = true, values = norm.kind == "form" or nil }, "patch")
  local ops = {}
  if patch.title ~= nil then
    norm.title = u.expect_string(patch.title, "patch.title", { empty = true })
  end
  if patch.values ~= nil then
    if type(patch.values) ~= "table" then
      fail("patch.values", "expected a table keyed by field id")
    end
    local by_id = {}
    for _, f in ipairs(norm.fields) do
      by_id[f.id] = f
    end
    local ids = vim.tbl_keys(patch.values)
    table.sort(ids)
    local wire = {}
    for _, id in ipairs(ids) do
      local f = by_id[id]
      if not f then
        fail("patch.values." .. tostring(id), "no such field")
      end
      local ok, res = coerce(f, patch.values[id])
      if not ok then
        fail("patch.values." .. id, res)
      end
      wire[id] = res
    end
    for id, v in pairs(wire) do
      by_id[id].value = v
    end
    if next(wire) ~= nil then
      ops[#ops + 1] = { path = "values", value = wire }
    end
  end
  return ops
end

--- The plugin's message for `text`, or nil when it is fine (or the validator itself threw).
local function validation(session, text)
  local fn = session.norm.validate
  if not fn then
    return nil
  end
  local ok, res = pcall(fn, text)
  if not ok then
    report(session, "validate", res)
    return nil
  end
  if type(res) == "string" and res ~= "" then
    return res
  end
end

--- The dialog is answered: run the callback, then close the window with reason `select`.
local function answer(session, name, ...)
  if session.answered then
    return
  end
  session.answered = true
  session:call(name, ...)
  session:close "select"
end

local function event_confirm(session, p)
  if p.action ~= "choice" then
    error(("unknown confirm action %q"):format(tostring(p.action)))
  end
  local key = p.value
  for _, c in ipairs(session.norm.choices) do
    if c.key == key then
      return answer(session, "on_choice", key)
    end
  end
  error(("%s is not a choice of this dialog"):format(vim.inspect(key)))
end

local function event_input(session, p)
  local text = p.value
  if type(text) ~= "string" then
    error "the text of an input event must be a string"
  end
  if p.action == "change" then
    local msg = validation(session, text)
    session:send("patch", { ops = { { path = "error", value = { text = text, message = msg or "" } } } })
  elseif p.action == "complete" then
    local fn = session.norm.complete
    local items = {}
    if fn then
      local ok, res = pcall(fn, text)
      if not ok then
        report(session, "complete", res)
      elseif type(res) == "table" then
        for _, c in ipairs(res) do
          if type(c) == "string" and not c:find "\n" then
            items[#items + 1] = c
          end
        end
      end
    end
    session:send("patch", { ops = { { path = "completions", value = { base = text, items = items } } } })
  elseif p.action == "submit" then
    local msg = validation(session, text)
    if msg then
      session:send("patch", { ops = { { path = "error", value = { text = text, message = msg } } } })
      return
    end
    if session.norm.history_id then
      history.add(session.norm.history_id, text)
    end
    answer(session, "on_submit", text)
  else
    error(("unknown input action %q"):format(tostring(p.action)))
  end
end

local function event_form(session, p)
  local norm = session.norm
  if p.action == "change" then
    local field
    for _, f in ipairs(norm.fields) do
      if f.id == p.row then
        field = f
      end
    end
    if not field then
      error(("no field %s"):format(vim.inspect(p.row)))
    end
    local ok, res = coerce(field, p.value)
    if not ok then
      error(("field %s: %s"):format(field.id, res))
    end
    field.value = res
    session:call("on_change", field.id, res)
  elseif p.action == "submit" then
    local values, err = M.clean_values(norm, p.value)
    if not values then
      error(err)
    end
    for _, f in ipairs(norm.fields) do
      f.value = values[f.id]
    end
    answer(session, "on_submit", values)
  else
    error(("unknown form action %q"):format(tostring(p.action)))
  end
end

local HANDLERS = { confirm = event_confirm, input = event_input, form = event_form }

--- An event from the TUI of a dialog window (the `ready` event is the session's own).
--- @param session table
--- @param p table the event payload
function M.on_event(session, p)
  if p.action == "ready" then
    return session:mark_ready()
  end
  if p.action == "key" then
    -- a key of the spec's `keys` table, pressed in the TUI: the plugin's `on_action(action, ctx)`
    local k = modal_keys.find(session.norm.keys, p.value)
    if not k then
      error(("%s is not an action of this dialog's keys"):format(vim.inspect(p.value)))
    end
    local function run()
      session:call("on_action", k.action, { handle = session.api, dialog = session.norm.kind })
    end
    if k.danger and k.confirm ~= false then
      return require("opentui.pane").confirm_then(session.norm.renderer, k, nil, run, nil)
    end
    return run()
  end
  HANDLERS[session.norm.kind](session, p)
end

return M
