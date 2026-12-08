--- The Lua end of the live channel to the TUI (the TypeScript end is ts/src/lib/rpc.ts).
---
--- TUI to Lua: the binary calls `nvim_exec_lua("return require('opentui.rpc').dispatch(...)", { envelope })`.
--- Lua to TUI: `vim.rpcnotify(chan, "opentui", envelope)`, the channel id learned from `hello`.
--- Every message is `{ v = 1, session, name, payload }`; the shapes are in ts/src/lib/protocol.schema.json.
---
--- `dispatch` accepts only the names below, only for a live session, and never evaluates anything
--- the TUI sends: a name is looked up in a fixed table, a payload is data.
local M = {}

M.PROTOCOL = 1
M.METHOD = "opentui"

--- Messages the TUI may send. Anything else is refused.
M.TUI_TO_LUA = {
  hello = true,
  event = true,
  legend = true,
  closing = true,
  title = true,
  call = true,
  resize_request = true,
  log = true,
  child_closed = true,
}
--- Messages Lua sends.
M.LUA_TO_TUI = {
  mount = true,
  theme = true,
  patch = true,
  close = true,
  emit = true,
  focus = true,
  child_open = true,
  child_drop = true,
}

--- Wire: replaced by tests with a recorder.
--- @type fun(chan: integer, envelope: table)
M.transport = function(chan, envelope)
  vim.rpcnotify(chan, M.METHOD, envelope)
end

--- @param session table a live session (see opentui.session): id, chan
--- @param name string
--- @param payload table
--- @return boolean sent
function M.send(session, name, payload)
  if not M.LUA_TO_TUI[name] then
    error("opentui.rpc: refusing to send unknown message " .. tostring(name), 2)
  end
  if not session.chan then
    return false
  end
  M.transport(session.chan, { v = M.PROTOCOL, session = session.id, name = name, payload = payload or {} })
  return true
end

--- Entry point for the TUI. Never raises: a refusal is `{ ok = false, error = "..." }` so a bad
--- message cannot break `nvim_exec_lua` or the caller.
--- @param env table the envelope
--- @return { ok: boolean, error: string|nil, result: any }
function M.dispatch(env)
  if type(env) ~= "table" then
    return { ok = false, error = "message is not a table" }
  end
  if env.v ~= M.PROTOCOL then
    return {
      ok = false,
      error = ("unsupported protocol version %s (this side speaks %d)"):format(tostring(env.v), M.PROTOCOL),
    }
  end
  if type(env.session) ~= "string" or env.session == "" then
    return { ok = false, error = "missing session" }
  end
  if type(env.name) ~= "string" or not M.TUI_TO_LUA[env.name] then
    return { ok = false, error = ("unknown message %q"):format(tostring(env.name)) }
  end
  if type(env.payload) ~= "table" then
    return { ok = false, error = "payload is not a table" }
  end
  local session = require("opentui.session").get(env.session)
  if not session then
    return { ok = false, error = ("no live session %q"):format(env.session) }
  end
  local ok, res = pcall(session.handle, session, env.name, env.payload)
  if not ok then
    vim.schedule(function()
      vim.notify(("opentui: handling %q failed: %s"):format(env.name, tostring(res)), vim.log.levels.ERROR)
    end)
    return { ok = false, error = tostring(res) }
  end
  -- `call` and `resize_request` answer with their own `{ ok, result|error }`.
  if type(res) == "table" and type(res.ok) == "boolean" then
    return res
  end
  return { ok = true }
end

return M
