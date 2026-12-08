--- One session per open window: the validated spec, the callbacks (which never leave Lua), the
--- terminal job, the RPC channel, and the teardown that leaves nothing behind. Sessions are
--- looked up by the id the TUI carries in every message (`OPENTUI_NVIM_SESSION`).
local rpc = require "opentui.rpc"
local specs = require "opentui.spec"
local dialog = require "opentui.dialog"
local pane = require "opentui.pane"
local app = require "opentui.app"
local log = require "opentui.log"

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

--- @return table|nil the live session whose float is the window `win`
function M.by_win(win)
  for _, s in pairs(sessions) do
    local f = s.term and s.term.float
    if f and f.win == win and s.state ~= "closed" then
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

--- The message a TUI sent, already checked by rpc.dispatch (name known, session live). What the
--- handler returns, when it is a table with `ok`, is the answer the TUI gets (`call`,
--- `resize_request`); any other return is a plain acknowledgement.
function Session:handle(name, payload)
  local h = self["on_" .. name]
  return h(self, payload)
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
  if self.parent then
    -- a stacked window speaks on its parent's connection: the channel is the parent's
    if p.chan ~= self.parent.chan then
      error(("channel %s is not the connection of this window's parent"):format(tostring(p.chan)))
    end
  elseif not M.check_chan(p.chan, self.id) then
    error(("channel %s is not this session's client"):format(tostring(p.chan)))
  end
  self.chan = p.chan
  self.features = p.features
  self.state = "mounted"
  self.binary_version = p.binary_version
  local theme = self.theme_message()
  local width, height = 80, 24
  if self.term and self.term.size then
    width, height = self.term.size()
  end
  local legend = require("opentui.legend_style").get()
  self:send("mount", {
    spec = self:wire(),
    theme = theme,
    legend = legend,
    -- the resolved settings (05-rpc-protocol.md): the TUI never reads the settings file itself
    settings = { legend = legend, rules = require("opentui.settings").get() },
    icons = vim.deepcopy(require("opentui.config").get().icons),
    size = { width = width, height = height },
    capabilities = { truecolor = theme.truecolor },
  })
end

--- The TUI drew its first frame: send what was patched before that.
function Session:mark_ready()
  self.ready = true
  self.ready_at = vim.uv.hrtime()
  for _, m in ipairs(self.queue) do
    self:send(m[1], m[2])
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
  if kind == "app" then
    -- An app talks through `call`; it has no rows or marks of its own to route. Only the keys of
    -- its spec arrive as events.
    if p.action == "key" then
      local k = require("opentui.modal_keys").find(self.norm.keys, p.value)
      if not k then
        error(("%s is not an action of this app's keys"):format(vim.inspect(p.value)))
      end
      local function run()
        self:call("on_action", k.action, { handle = self.api, dialog = "app" })
      end
      if k.danger and k.confirm ~= false then
        return pane.confirm_then(self.norm.renderer, k, nil, run, nil)
      end
      run()
    end
    return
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
    -- the user marked or unmarked a row (never `h:mark`, which the plugin did itself)
    return self:call("on_marks", vim.deepcopy(p.marked or {}), self:context(p))
  elseif p.action == "select" then
    local ctx = self:context(p)
    self:call("on_select", ctx.row, ctx)
  else
    local ctx = self:context(p)
    local key = pane.danger_key(self.norm, p.action)
    if key then
      local names = pane.marked_names(ctx.marked, function(id)
        return (specs.find_row(self.norm, id))
      end)
      return pane.confirm_then(self.norm.renderer, key, ctx.row, function()
        self:call("on_action", p.action, ctx)
      end, names)
    end
    self:call("on_action", p.action, ctx)
  end
end

function Session:on_legend(p)
  local items = p.items
  if self.norm.kind == "app" and self.norm.keys and #self.norm.keys > 0 then
    -- the keys of the spec join the app's own legend, before its last entry (close)
    items = vim.list_slice(items, 1, #items - 1)
    for _, e in ipairs(require("opentui.modal_keys").entries(self.norm.keys)) do
      items[#items + 1] = { key = e[1], desc = e[2] }
    end
    if #p.items > 0 then
      items[#items + 1] = p.items[#p.items]
    end
  end
  if self.term and self.term.set_legend then
    self.term.set_legend(items, p.drop)
  end
end

function Session:on_closing(p)
  self.close_reason = p.reason
end

--- A stacked window ended inside its parent's process (the user closed it, or it answered `close`).
function Session:on_child_closed(p)
  if not self.parent then
    error "child_closed from a window that is not stacked on another"
  end
  self.close_reason = self.close_reason or p.reason
  self:teardown(self.close_reason)
end

--- Close the windows stacked on this one at once: their overlays go with this window's process, so
--- nobody is left to answer a polite `close`. Their `on_close` hears "parent".
function Session:close_children()
  for _, c in pairs(self.children) do
    c.close_reason = "parent"
    c:teardown "parent"
  end
end

--- Apply ops to the TUI now, or once it is ready.
function Session:patch(ops)
  if #ops == 0 then
    return
  end
  self:later("patch", { ops = ops })
end

--- Send a message now, or once the TUI has drawn its first frame (in order with the patches).
--- @param name string
--- @param payload table
function Session:later(name, payload)
  if self.ready then
    self:send(name, payload)
  else
    self.queue[#self.queue + 1] = { name, payload }
  end
end

--- Send the app a named event (`h:emit`).
--- @param name string
--- @param payload any
function Session:emit(name, payload)
  if payload == nil then
    payload = vim.NIL
  end
  self:later("emit", { name = name, payload = payload })
end

--- The app (or any window) changed its title.
function Session:on_title(p)
  self.norm.title = p.text
  -- `danger` absent means the normal title: an app that stops warning just sets a plain title
  self.norm.danger = p.danger == true
  if self.term and self.term.set_title then
    self.term.set_title(p.text, self.norm.danger)
  end
end

--- The app calls one of the handlers its spec declared. Returns the answer for the app.
function Session:on_call(p)
  if self.norm.kind ~= "app" then
    return { ok = false, error = "this window has no handlers (only ui.app windows can call)" }
  end
  local res = app.call(self.norm, p.handler, p.payload, { handle = self.api, session = self.id })
  if self.state == "closed" then
    -- the process died while the handler was working: nobody is waiting for the answer
    return { ok = false, error = "the window closed while the handler was running" }
  end
  if not res.ok then
    log.write("warn", self.norm.id, res.error)
  end
  return res
end

--- The app asks for another size. The answer is the size it got after the clamp to the screen.
function Session:on_resize_request(p)
  local width, height = app.clamp(p.width, p.height, require("popup.geometry").env())
  if self.term and self.term.resize then
    self.term.resize(width, height)
  end
  return { ok = true, result = { width = width, height = height } }
end

--- A line from the app for the log file.
function Session:on_log(p)
  if not log.valid_level(p.level) then
    return { ok = false, error = ("unknown log level %q"):format(tostring(p.level)) }
  end
  log.write(p.level, self.norm.id, p.message)
end

--- Tell the app when the window gains or loses the keyboard (a dialog opened on top of it, a
--- jump elsewhere). Apps only; sent when the answer changes.
function Session:track_focus()
  local win = self.term and self.term.float and self.term.float.win
  if not win or self.norm.kind ~= "app" then
    return
  end
  local group = vim.api.nvim_create_augroup("opentui_focus_" .. self.id:gsub("%W", "_"), { clear = true })
  self.focus_group = group
  local function check()
    if self.state ~= "mounted" then
      return
    end
    local focused = vim.api.nvim_get_current_win() == win
    if focused ~= self.focused then
      self.focused = focused
      self:send("focus", { focused = focused })
      -- a window that is not modal is entered with `<C-w>w` or a click: that lands in normal mode
      -- of a terminal buffer, and the app wants the keys
      if focused and self.norm.modal == false and vim.bo[vim.api.nvim_win_get_buf(win)].buftype == "terminal" then
        vim.cmd "startinsert"
      end
    end
  end
  -- a window that is not modal opened without the cursor: the app (which starts out focused) is
  -- told once it has drawn its first frame
  self.focused = vim.api.nvim_get_current_win() == win
  if not self.focused then
    self:later("focus", { focused = false })
  end
  vim.api.nvim_create_autocmd({ "WinEnter", "WinLeave" }, {
    group = group,
    callback = function()
      -- WinLeave fires before the new window is current: look again once the move is done.
      vim.schedule(check)
    end,
  })
end

function Session:is_open()
  return self.state ~= "closed"
end

--- Is the cursor in this window's float?
function Session:in_float()
  local f = self.term and self.term.float
  return f ~= nil and f.win ~= nil and vim.api.nvim_win_is_valid(f.win) and vim.api.nvim_get_current_win() == f.win
end

--- Put the cursor back in the window that was current when the list opened, if it still exists and
--- the cursor is still in the float: a plugin that closes the list with `ctx.handle:close("select")`
--- can open a file in the very next line. The float is hidden at once; the process exits behind it.
function Session:restore_focus()
  local origin = self.origin
  if not (origin and vim.api.nvim_win_is_valid(origin)) then
    return
  end
  if self:in_float() then
    pcall(vim.api.nvim_set_current_win, origin)
  end
  local f = self.term and self.term.float
  if f and f.win and vim.api.nvim_win_is_valid(f.win) and vim.api.nvim_get_current_win() ~= f.win then
    pcall(vim.api.nvim_win_set_config, f.win, { hide = true })
  end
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
  self:close_children()
  self:restore_focus()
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
--- @param code integer|nil the process's exit code
function Session:teardown(reason, tail, code)
  if self.state == "closed" then
    return
  end
  self.state = "closed"
  reason = reason or self.close_reason or "quit"
  self:close_children()
  if self.parent then
    self.parent.children[self.id] = nil
  end
  if self.timer and not self.timer:is_closing() then
    self.timer:stop()
    self.timer:close()
  end
  self.timer = nil
  if self.focus_group then
    pcall(vim.api.nvim_del_augroup_by_id, self.focus_group)
    self.focus_group = nil
  end
  if self.unsubscribe then
    self.unsubscribe()
    self.unsubscribe = nil
  end
  local had_focus = self:in_float()
  if self.term and self.term.close_float then
    self.term.close_float()
  end
  if had_focus then
    -- whichever window Neovim lands on after the float, the cursor goes back to where the list was opened
    local origin = self.origin
    if origin and vim.api.nvim_win_is_valid(origin) and vim.api.nvim_get_current_win() ~= origin then
      pcall(vim.api.nvim_set_current_win, origin)
    end
  end
  sessions[self.id] = nil
  dialog.cancel(self)
  if reason == "error" and code and code ~= 0 then
    -- also with no output at all: a window that vanishes without a word is the worst answer
    local msg = ("opentui: the window process stopped (exit %d)."):format(code)
    if tail and #tail > 0 then
      msg = msg .. " Last output:\n" .. table.concat(tail, "\n")
    end
    notify(msg, vim.log.levels.ERROR)
  elseif reason == "error" and tail and #tail > 0 then
    notify("opentui: the window process stopped. Last output:\n" .. table.concat(tail, "\n"), vim.log.levels.ERROR)
  end
  self:call("on_close", reason)
  if self.on_closed then
    self.on_closed(self, reason)
  end
  -- what the window and its plugin dropped is free now: give the C heap back (debounced, glibc only)
  require("opentui.heap").release()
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
  self:teardown(reason, tail, code)
end

--- @param norm table from opentui.spec
--- @param o { launch: fun(opts: table): table, theme_message: (fun(): table)|nil, parent: table|nil } `parent`: the session whose process draws this window (see opentui.child), `launch` then comes from `child.launcher`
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
    children = {},
    parent = o.parent,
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
  if o.parent then
    o.parent.children[id] = session
  end
  -- where the cursor goes back to when the window closes
  session.origin = vim.api.nvim_get_current_win()
  session.unsubscribe = require("opentui.theme").subscribe(function()
    if session.chan and session.state == "mounted" then
      session:send("theme", session.theme_message())
    end
  end)
  -- Default size: fit the content, never more than 92% of the editor (the float is widened to its
  -- legend once the TUI publishes it). An app has no content to measure: it gets the configured
  -- float size until it asks for another (`resize_request`).
  local kind = norm.kind or "list"
  local width, height, args = norm.width, norm.height, { "host" }
  if kind == "app" then
    args = { "app", norm.entry }
  else
    -- A list with a pane is sized by pane.estimate, which leaves room for the pane; every other
    -- body is at least pane.MIN_WIDTH wide (the host draws nothing below 28 cells).
    local estimate = kind == "list" and not norm.preview and specs.estimate
      or (vim.tbl_contains(dialog.KINDS, kind) and dialog.estimate or pane.estimate)
    local ew, eh = estimate(norm)
    if not vim.tbl_contains(dialog.KINDS, kind) then
      -- a window of three short rows would otherwise open narrower than the host can draw
      ew, eh = math.max(ew, pane.MIN_WIDTH), math.max(eh, 8)
    end
    width = width or math.min(ew, math.floor(vim.o.columns * 0.92))
    height = height or math.min(eh, math.floor(vim.o.lines * 0.92))
  end
  local ok, term = pcall(o.launch, {
    args = args,
    title = norm.title or "opentui",
    danger = norm.danger,
    level = norm.level,
    env = { OPENTUI_NVIM_SESSION = id },
    width = width,
    height = height,
    explicit_width = norm.width ~= nil or nil,
    position = norm.position,
    size = norm.size,
    modal = norm.modal,
    on_exit = function(code, tail)
      session:exited(code, tail)
    end,
  })
  if not ok or not term then
    session.state = "closed"
    sessions[id] = nil
    if o.parent then
      o.parent.children[id] = nil
    end
    session.unsubscribe()
    session.unsubscribe = nil
    error(ok and "could not open the window" or term, 0)
  end
  session.term = term
  session:track_focus()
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
