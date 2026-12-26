--- `ui.app`: a plugin's own screen. The plugin ships a `.tsx` entry; the binary loads it on the
--- shared widget library and the window talks to Lua over the same channel as a spec window:
---
---   • `args` reach the app as one JSON object (the `mount` message), never as argv;
---   • the app calls `handlers` with `call` (request and answer); an unknown name is refused;
---   • Lua sends `emit` events (`h:emit(name, payload)`) and `focus` changes to the app;
---   • the app asks for a title (`title`), a size (`resize_request`, clamped here) and writes `log`.
---
--- This module is the pure half: validation with field paths, the wire form, the clamp and the
--- handler dispatch. The session wires it to the channel. Apps have no popup fallback.
local M = {}

local TOP = {
  id = true,
  title = true,
  entry = true,
  args = true,
  handlers = true,
  on_close = true,
  width = true,
  height = true,
  modal = true,
  position = true,
  size = true,
  focus_key = true,
  renderer = true,
  keys = true,
  on_action = true,
}

--- The smallest and the biggest window an app may ask for.
--- They are Window's MIN_SIZE (28x6) in the TUI: below it AppWindow draws "window too small"
--- instead of the app. protocol.schema.json `limits` holds the numbers and both test suites check them.
M.MIN_WIDTH, M.MIN_HEIGHT = 28, 6

local function fail(path, msg)
  error(("%s: %s"):format(path, msg), 0)
end

local function typename(v)
  return v == nil and "nil" or type(v)
end

--- Raise unless `v` can cross the wire as JSON (no functions, userdata or threads, no cycles).
--- @param v any
--- @param path string
--- @param seen table|nil
function M.check_data(v, path, seen)
  local t = type(v)
  if t == "function" or t == "userdata" or t == "thread" then
    if v == vim.NIL then
      return
    end
    fail(path, ("a %s cannot be sent to the app"):format(t))
  elseif t == "table" then
    seen = seen or {}
    if seen[v] then
      fail(path, "contains itself")
    end
    seen[v] = true
    for k, val in pairs(v) do
      if type(k) ~= "string" and type(k) ~= "number" then
        fail(path, ("has a key of type %s"):format(type(k)))
      end
      M.check_data(val, ("%s.%s"):format(path, tostring(k)), seen)
    end
    seen[v] = nil
  end
end

--- Validate a spec and return the local copy (the handlers stay here).
--- @param spec table
--- @return table norm
function M.normalize(spec)
  if type(spec) ~= "table" then
    fail("spec", "expected a table, got " .. typename(spec))
  end
  for k in pairs(spec) do
    if not TOP[k] then
      fail("spec." .. tostring(k), "unknown field")
    end
  end
  if type(spec.id) ~= "string" or spec.id == "" then
    fail("spec.id", "expected non-empty string, got " .. typename(spec.id))
  end
  if type(spec.entry) ~= "string" or spec.entry == "" then
    fail("spec.entry", "expected the path of a .ts or .tsx file, got " .. typename(spec.entry))
  end
  if spec.title ~= nil and type(spec.title) ~= "string" then
    fail("spec.title", "expected string, got " .. typename(spec.title))
  end
  if spec.renderer ~= nil and spec.renderer ~= "auto" and spec.renderer ~= "opentui" then
    fail(
      "spec.renderer",
      ('an app has no popup fallback: expected "auto" or "opentui", got %s'):format(vim.inspect(spec.renderer))
    )
  end
  for _, k in ipairs { "width", "height" } do
    if spec[k] ~= nil and (type(spec[k]) ~= "number" or spec[k] <= 0) then
      fail("spec." .. k, "expected a number > 0, got " .. vim.inspect(spec[k]))
    end
  end
  if spec.modal ~= nil and type(spec.modal) ~= "boolean" then
    fail("spec.modal", "expected boolean, got " .. typename(spec.modal))
  end
  -- placement: `position` pins the window to an edge, `size` is its width (left, right) or height (bottom)
  local placement = require "opentui.placement"
  if spec.position ~= nil and not placement.valid(spec.position) then
    fail(
      "spec.position",
      ('expected "center", "right", "left", "bottom" or "full", got %s'):format(vim.inspect(spec.position))
    )
  end
  local edge = placement.axis(spec.position)
  if spec.size ~= nil then
    if type(spec.size) ~= "number" or spec.size <= 0 then
      fail("spec.size", "expected a number > 0, got " .. vim.inspect(spec.size))
    end
    if not edge then
      fail(
        "spec.size",
        'only with position "right", "left" or "bottom" (a centred window takes width and height, a full one the whole editor)'
      )
    end
  end
  if edge then
    for _, k in ipairs { "width", "height" } do
      if spec[k] ~= nil then
        fail("spec." .. k, ("a window at the %s edge is sized by `size`, not width and height"):format(spec.position))
      end
    end
  end
  if spec.position == "full" then
    for _, k in ipairs { "width", "height" } do
      if spec[k] ~= nil then
        fail("spec." .. k, "a full window takes the whole editor")
      end
    end
  end
  if spec.focus_key ~= nil then
    if type(spec.focus_key) ~= "string" or spec.focus_key == "" then
      fail("spec.focus_key", 'expected a non-empty key such as "<C-w>m", got ' .. vim.inspect(spec.focus_key))
    end
    if spec.modal ~= false then
      fail("spec.focus_key", "only with modal = false (a modal window already has the keyboard)")
    end
  end
  if spec.on_close ~= nil and type(spec.on_close) ~= "function" then
    fail("spec.on_close", "expected function, got " .. typename(spec.on_close))
  end
  -- the same `keys` table as every modal kind: the legend shows it, a press runs `on_action`
  local ok_keys, app_keys = pcall(require("opentui.modal_keys").normalize, spec.keys, "spec.keys", { kind = "app" })
  if not ok_keys then
    error(app_keys, 0)
  end
  if spec.on_action ~= nil and type(spec.on_action) ~= "function" then
    fail("spec.on_action", "expected function, got " .. typename(spec.on_action))
  end
  if spec.on_action and #app_keys == 0 then
    fail("spec.on_action", "only with keys")
  end
  local entry = vim.fn.fnamemodify(vim.fn.expand(spec.entry), ":p")
  if vim.fn.filereadable(entry) == 0 then
    fail("spec.entry", ("cannot read %s"):format(entry))
  end
  local args = spec.args
  if args == nil then
    args = vim.empty_dict()
  else
    if type(args) ~= "table" or (next(args) ~= nil and vim.islist(args)) then
      fail("spec.args", "expected a table of named values (one JSON object), got " .. vim.inspect(args))
    end
    M.check_data(args, "spec.args")
    if next(args) == nil then
      args = vim.empty_dict()
    end
  end
  local handlers = {}
  if spec.handlers ~= nil then
    if type(spec.handlers) ~= "table" or vim.islist(spec.handlers) and #spec.handlers > 0 then
      fail("spec.handlers", "expected a table of name = function")
    end
    for name, fn in pairs(spec.handlers) do
      if type(name) ~= "string" or name == "" then
        fail("spec.handlers", ("a handler name must be a non-empty string, got %s"):format(vim.inspect(name)))
      end
      if type(fn) ~= "function" then
        fail("spec.handlers." .. name, "expected function, got " .. typename(fn))
      end
      handlers[name] = fn
    end
  end
  return {
    kind = "app",
    id = spec.id,
    title = spec.title,
    entry = entry,
    args = args,
    handlers = handlers,
    keys = app_keys,
    on_action = spec.on_action,
    on_close = spec.on_close,
    width = spec.width,
    height = spec.height,
    modal = spec.modal,
    position = spec.position,
    size = spec.size,
    focus_key = spec.focus_key,
    renderer = spec.renderer,
  }
end

--- The handler names, sorted.
--- @param norm table
--- @return string[]
function M.handler_names(norm)
  local names = vim.tbl_keys(norm.handlers)
  table.sort(names)
  return names
end

--- What `mount` carries: no functions, the handler names only.
--- @param norm table
--- @return table
function M.wire(norm)
  return {
    kind = "app",
    id = norm.id,
    title = norm.title,
    entry = norm.entry,
    args = norm.args,
    handlers = M.handler_names(norm),
    keys = require("opentui.modal_keys").wire(norm.keys),
    has_on_action = norm.on_action ~= nil or nil,
  }
end

--- An app takes `title` and `danger` (the title in the danger colour) only: it owns the rest.
--- @param norm table
--- @param patch table
--- @return table[] ops always empty
function M.patch_ops(norm, patch)
  if type(patch) ~= "table" then
    fail("patch", "expected a table, got " .. typename(patch))
  end
  for k, v in pairs(patch) do
    if k ~= "title" and k ~= "danger" then
      fail(
        "patch." .. tostring(k),
        "an app window takes only `title` and `danger`; send the rest with h:emit(name, payload)"
      )
    end
    if k == "title" and type(v) ~= "string" then
      fail("patch.title", "expected string, got " .. typename(v))
    end
    if k == "danger" and type(v) ~= "boolean" then
      fail("patch.danger", "expected boolean, got " .. typename(v))
    end
  end
  if patch.title ~= nil then
    norm.title = patch.title
  end
  if patch.danger ~= nil then
    norm.danger = patch.danger
  end
  return {}
end

--- Clamp a requested inner size to the screen. The float adds its own border, so the inner width
--- is at most `columns - 2`, the height at most the usable lines minus the border.
--- @param width number
--- @param height number
--- @param env { columns: integer, lines: integer, cmdheight: integer }
--- @return integer width
--- @return integer height
function M.clamp(width, height, env)
  local max_w = math.max(M.MIN_WIDTH, env.columns - 2)
  local max_h = math.max(M.MIN_HEIGHT, env.lines - env.cmdheight - 1 - 2)
  width = math.floor(tonumber(width) or M.MIN_WIDTH)
  height = math.floor(tonumber(height) or M.MIN_HEIGHT)
  return math.max(M.MIN_WIDTH, math.min(width, max_w)), math.max(M.MIN_HEIGHT, math.min(height, max_h))
end

--- Turn whatever a handler returned into something the wire carries: data as it is, `nil` as
--- nothing, anything else (a function, a cycle) as an error.
--- @param value any
--- @return boolean ok
--- @return any value_or_error
function M.wire_result(value)
  local ok, err = pcall(M.check_data, value, "result")
  if not ok then
    return false, tostring(err)
  end
  return true, value
end

--- Run the handler `name` of `norm` with `payload`. Never raises.
--- @param norm table
--- @param name string
--- @param payload any
--- @param ctx table passed as the second argument: `{ handle }`
--- @return { ok: boolean, result: any, error: string|nil }
function M.call(norm, name, payload, ctx)
  local fn = norm.handlers[name]
  if not fn then
    local names = M.handler_names(norm)
    return {
      ok = false,
      error = ('unknown handler "%s" (this window declares: %s)'):format(
        name,
        #names > 0 and table.concat(names, ", ") or "none"
      ),
    }
  end
  if payload == vim.NIL then
    payload = nil
  end
  local ok, res = pcall(fn, payload, ctx)
  if not ok then
    return { ok = false, error = ('handler "%s" failed: %s'):format(name, tostring(res)) }
  end
  local sent, value = M.wire_result(res)
  if not sent then
    return { ok = false, error = ('handler "%s" returned something that is not data: %s'):format(name, value) }
  end
  return { ok = true, result = value }
end

return M
