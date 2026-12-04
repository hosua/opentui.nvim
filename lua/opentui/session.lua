--- One session per open window: the validated spec, the callbacks (which never leave Lua), the
--- terminal job, the RPC channel, and the teardown that leaves nothing behind. Sessions are
--- looked up by the id the TUI carries in every message (`OPENTUI_NVIM_SESSION`).
local rpc = require "opentui.rpc"
local specs = require "opentui.spec"
local dialog = require "opentui.dialog"
local pane = require "opentui.pane"

local M = {}

--- Milliseconds to wait for a polite exit after `close` before the job is stopped.
M.CLOSE_GRACE = 1000

--- @type table<string, table>
local sessions = {}
local counter = 0

--- Called when a protocol mismatch closes a window: rebuilds a stale binary. Tests replace it.
--- @type fun()
M.on_mismatch = function()
  require("opentui.build").ensure(function() end)
end

--- @return table|nil
function M.get(id)
  return sessions[id]
end

--- @return integer
function M.count()
  local n = 0
  for _ in pairs(sessions) do
    n = n + 1
  end
  return n
end

--- @return table|nil the live session showing the list `id`
function M.by_list(list_id)
  for _, s in pairs(sessions) do
    if s.norm.id == list_id then
      return s
    end
  end
end

--- Whether `chan` is this session's own RPC client: an rpc channel whose client info carries the
--- session id (the binary sets it with nvim_set_client_info). Tests replace it with a stub.
--- @type fun(chan: integer, session_id: string): boolean
M.check_chan = function(chan, session_id)
  if type(chan) ~= "number" then
    return false
  end
  local ok, info = pcall(vim.api.nvim_get_chan_info, chan)
  if not ok or type(info) ~= "table" or info.mode ~= "rpc" then
    return false
  end
  local attrs = info.client and info.client.attributes or {}
  return attrs.session == session_id
end

local Session = {}
Session.__index = Session

local function notify(msg, level)
  vim.schedule(function()
    vim.notify(msg, level or vim.log.levels.WARN)
  end)
end

--- Run a plugin callback; a throwing callback is a notice, not a dead window.
function Session:call(name, ...)
  local fn = self.norm[name]
  if not fn then
    return
  end
  local ok, err = pcall(fn, ...)
  if not ok then
    notify(("opentui: %s of %q failed: %s"):format(name, self.norm.id, tostring(err)), vim.log.levels.ERROR)
  end
end

--- What a callback gets besides the row: the section, the marked rows, the query, the handle.
function Session:context(payload)
  local row, section
  if payload.row then
    row, section = specs.find_row(self.norm, payload.row)
  end
  if not section and payload.section then
    section = specs.section(self.norm, payload.section)
  end
  local marked = {}
  for _, id in ipairs(self.marked) do
    marked[#marked + 1] = id
  end
  return {
    row = row,
    section = section and { id = section.id, title = section.title } or nil,
    marked = marked,
    query = self.query,
    handle = self.api,
  }
end

--- The wire form of this window's spec, whatever its kind.
function Session:wire()
  return require("opentui.ui").wire(self.norm)
end

function Session:send(name, payload)
  return rpc.send(self, name, payload)
end

--- The message a TUI sent, already checked by rpc.dispatch (name known, session live).
function Session:handle(name, payload)
  local h = self["on_" .. name]
  h(self, payload)
end

function Session:on_hello(p)
  if p.protocol ~= rpc.PROTOCOL then
    notify(
      ("opentui: the binary speaks protocol %s, this plugin speaks %d. Closing the window and rebuilding the binary."):format(
        tostring(p.protocol),
        rpc.PROTOCOL
      ),
      vim.log.levels.ERROR
    )
    self.close_reason = "error"
    self:close "error"
    vim.schedule(M.on_mismatch)
    return
  end
  if not M.check_chan(p.chan, self.id) then
    error(("channel %s is not this session's client"):format(tostring(p.chan)))
  end
  self.chan = p.chan
  self.state = "mounted"
  self.binary_version = p.binary_version
  local theme = self.theme_message()
  local width, height = 80, 24
  if self.term and self.term.size then
    width, height = self.term.size()
  end
  self:send("mount", {
    spec = self:wire(),
    theme = theme,
    size = { width = width, height = height },
    capabilities = { truecolor = theme.truecolor },
  })
end

--- The TUI drew its first frame: send what was patched before that.
function Session:mark_ready()
  self.ready = true
  self.ready_at = vim.uv.hrtime()
  for _, ops in ipairs(self.queue) do
    self:send("patch", { ops = ops })
  end
  self.queue = {}
  if self.on_ready then
    self.on_ready(self)
  end
end

function Session:on_event(p)
  local kind = self.norm.kind or "list"
  if p.action == "ready" then
    return self:mark_ready()
  end
  if vim.tbl_contains(dialog.KINDS, kind) then
    return dialog.on_event(self, p)
  end
  -- Tables, trees and tabs, and a list's preview and tab-borne events, have their own handler.
  if kind ~= "list" or p.action == "preview" or p.tab ~= nil then
    return pane.on_event(self, p)
  end
  if p.marked then
    self.marked = vim.deepcopy(p.marked)
  end
  if p.query ~= nil then
    self.query = p.query
  end
  if p.action == "marks" then
    return
  elseif p.action == "select" then
    local ctx = self:context(p)
    self:call("on_select", ctx.row, ctx)
  else
    local ctx = self:context(p)
    local key = pane.danger_key(self.norm, p.action)
    if key then
      return pane.confirm_then(self.norm.renderer, key, ctx.row, function()
        self:call("on_action", p.action, ctx)
      end)
    end
    self:call("on_action", p.action, ctx)
  end
end

function Session:on_legend(p)
  if self.term and self.term.set_legend then
    self.term.set_legend(p.items, p.drop)
  end
end

function Session:on_closing(p)
  self.close_reason = p.reason
end

--- Apply ops to the TUI now, or once it is ready.
function Session:patch(ops)
  if #ops == 0 then
    return
  end
  if self.ready then
    self:send("patch", { ops = ops })
  else
    self.queue[#self.queue + 1] = ops
  end
end

function Session:is_open()
  return self.state ~= "closed"
end

--- Ask the TUI to exit; stop the job if it does not.
--- @param reason string|nil "quit" (default), "select", "replaced" or "error"
function Session:close(reason)
  if self.state == "closed" or self.state == "closing" then
    return
  end
  reason = reason or "quit"
  self.close_reason = self.close_reason or reason
  local polite = self.state == "mounted" and self.chan ~= nil
  self.state = "closing"
  if polite then
    self:send("close", { reason = reason })
  end
  local timer = assert(vim.uv.new_timer())
  self.timer = timer
  timer:start(
    polite and M.CLOSE_GRACE or 0,
    0,
    vim.schedule_wrap(function()
      if self.state ~= "closed" then
        if self.term and self.term.stop then
          self.term.stop()
        end
        self:teardown(self.close_reason)
      end
    end)
  )
end

--- Release everything the session owns, once: timer, theme subscription, float, registry
--- entry. Then `on_close(reason)`.
--- @param reason string|nil
--- @param tail string[]|nil last lines the process printed, shown when it died
function Session:teardown(reason, tail)
  if self.state == "closed" then
    return
  end
  self.state = "closed"
  reason = reason or self.close_reason or "quit"
  if self.timer and not self.timer:is_closing() then
    self.timer:stop()
    self.timer:close()
  end
  self.timer = nil
  if self.unsubscribe then
    self.unsubscribe()
    self.unsubscribe = nil
  end
  if self.term and self.term.close_float then
    self.term.close_float()
  end
  sessions[self.id] = nil
  dialog.cancel(self)
  if reason == "error" and tail and #tail > 0 then
    notify("opentui: the window process stopped. Last output:\n" .. table.concat(tail, "\n"), vim.log.levels.ERROR)
  end
  self:call("on_close", reason)
  if self.on_closed then
    self.on_closed(self, reason)
  end
end

--- The process ended (term.open's on_exit).
function Session:exited(code, tail)
  if self.state == "closed" then
    return
  end
  local reason = self.close_reason
  if not reason then
    reason = code == 0 and "quit" or "error"
  end
  self:teardown(reason, tail)
end

--- @param norm table from opentui.spec
--- @param o { launch: fun(opts: table): table, theme_message: (fun(): table)|nil }
--- @return table session
function M.new(norm, o)
  counter = counter + 1
  local id = ("otn-%d-%d"):format(vim.fn.getpid(), counter)
  local session = setmetatable({
    id = id,
    norm = norm,
    state = "starting",
    queue = {},
    marked = {},
    query = "",
    theme_message = o.theme_message or function()
      return require("opentui.theme").message()
    end,
  }, Session)
  for _, s in ipairs(norm.sections or {}) do
    if s.rows ~= "loading" then
      for _, r in ipairs(s.rows) do
        if r.marked then
          session.marked[#session.marked + 1] = r.id
        end
      end
    end
  end
  sessions[id] = session
  session.unsubscribe = require("opentui.theme").subscribe(function()
    if session.chan and session.state == "mounted" then
      session:send("theme", session.theme_message())
    end
  end)
  -- Default size: fit the content, never more than 92% of the editor (the float is widened to its
  -- legend once the TUI publishes it).
  local kind = norm.kind or "list"
  -- A list with a pane is sized by pane.estimate, which leaves room for the pane; every other
  -- body is at least pane.MIN_WIDTH wide (the host draws nothing below 28 cells).
  local estimate = kind == "list" and not norm.preview and specs.estimate
    or (vim.tbl_contains(dialog.KINDS, kind) and dialog.estimate or pane.estimate)
  local ew, eh = estimate(norm)
  if not vim.tbl_contains(dialog.KINDS, kind) then
    -- a window of three short rows would otherwise open narrower than the host can draw
    ew, eh = math.max(ew, pane.MIN_WIDTH), math.max(eh, 8)
  end
  local ok, term = pcall(o.launch, {
    args = { "host" },
    title = norm.title or "opentui",
    danger = norm.danger,
    env = { OPENTUI_NVIM_SESSION = id },
    width = norm.width or math.min(ew, math.floor(vim.o.columns * 0.92)),
    height = norm.height or math.min(eh, math.floor(vim.o.lines * 0.92)),
    on_exit = function(code, tail)
      session:exited(code, tail)
    end,
  })
  if not ok or not term then
    session.state = "closed"
    sessions[id] = nil
    session.unsubscribe()
    session.unsubscribe = nil
    error(ok and "could not open the window" or term, 0)
  end
  session.term = term
  return session
end

--- Test and shutdown helper: tear every session down.
function M.reset()
  for _, s in pairs(vim.deepcopy(vim.tbl_keys(sessions))) do
    local sess = sessions[s]
    if sess then
      if sess.term and sess.term.stop then
        pcall(sess.term.stop)
      end
      sess:teardown "quit"
    end
  end
end

return M
