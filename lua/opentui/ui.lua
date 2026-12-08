--- `require("opentui.ui")`: windows declared from Lua. Pass a plain table, get a handle; the
--- window is drawn by the OpenTUI host in a popup.nvim float (or by popup.list_menu when the
--- binary is not available). Plugin code owns data and actions and never draws.
---
---   local h = require("opentui.ui").list {
---     id = "my.menu", title = "Pick one",
---     sections = { { id = "a", title = "Things", rows = { { id = "x", label = "first", hint = "…" } } } },
---     keys = { { key = "t", desc = "tag", action = "tag" } },
---     on_select = function(row, ctx) end,
---     on_action = function(action, ctx) end,
---   }
---   h:set_rows("a", more_rows); h:close()
---
---   ui.confirm { title = "Discard", danger = true, lines = { "…" }, choices = { { key = "y", label = "discard" }, { key = "n", label = "keep", default = true } }, on_choice = function(key) end }
---   local key = ui.confirm.sync(spec)   -- blocks, returns the key (nil when cancelled)
---   ui.input { title = "Name", prompt = "Branch", default = "feature/", validate = fn, complete = fn, on_submit = function(text) end }
---   ui.form { title = "Settings", fields = { { id = "auto", label = "Autosave", type = "toggle", value = true } }, on_submit = function(values) end }
---   ui.toast({ "saved" }, { level = "ok" }); ui.notice({ "something to read" }, { level = "warn" })
---
---   ui.table { id = "procs", columns = { { id = "pid", title = "pid", align = "right" } }, rows = { { id = "1", cells = { pid = 1 } } }, on_select = fn }
---   ui.tree { id = "files", rows = { { id = "src", label = "src", children = { … } }, { id = "vendor", label = "vendor", lazy = true } }, on_expand = function(node, cb) cb(children) end }
---   ui.preview { id = "pick", rows = { { id = "a", label = "a.lua" } }, on_preview = function(row, cb) cb { file = row.id } end }
---   ui.tabs { id = "mgr", tabs = { { id = "s", title = "Sessions", spec = { sections = { … } } }, { id = "p", title = "Processes", spec = { columns = { … }, rows = { … } } } } }
---   a list, table or tree also takes `preview = { position = "right"|"bottom", on_preview = function(row, cb) end }`
---   h:busy("Fetching…"); h:idle(); h:select(id); h:select_tab("p"); h:set_rows(…)
---
--- Spec fields and the handle are documented in README.md ("Declaring a window from Lua") and
--- doc/opentui.txt. A bad spec raises with the field path before anything opens.
local specs = require "opentui.spec"
local dialog = require "opentui.dialog"
local pane = require "opentui.pane"
local app = require "opentui.app"

local M = {}

--- What this copy can do, as booleans (`ui.features.esc`, `.start`, `.search`, `.app`, …), so a
--- plugin feature-detects instead of probing the validator. See opentui.features.
M.features = require("opentui.features").features

--- Starts the host in a float and returns its OpenTUITerm; tests replace it with a fake.
--- @type fun(opts: table): table|nil
M.launch = function(opts)
  local _, ctl = require("opentui.term").open(opts)
  return ctl
end

--- Open handles by list id: one window per id.
--- @type table<string, table>
M.open_lists = {}

--- Milliseconds before `h:focus()` looks once more (a closing notice moves focus on its own).
M.FOCUS_RETRY_MS = 40

local Handle = {}
Handle.__index = Handle

local function notify(msg, level)
  vim.notify("opentui: " .. msg, level or vim.log.levels.WARN)
end

--- The patch operations for `patch`, applied to the local copy; raises on a bad patch.
--- @return table[] ops
function Handle:_ops(patch)
  local kind = self.norm.kind or "list"
  if kind == "list" then
    return specs.patch_ops(self.norm, patch)
  elseif kind == "app" then
    return app.patch_ops(self.norm, patch)
  elseif vim.tbl_contains(dialog.KINDS, kind) then
    return dialog.patch_ops(self.norm, patch)
  end
  return pane.patch_ops(self.norm, patch)
end

--- Send ops to the window, or redraw the popup fallback.
function Handle:_apply(ops, patch)
  local kind = self.norm.kind or "list"
  if self.session then
    if patch and (patch.title or patch.danger ~= nil) and self.session.term and self.session.term.set_title then
      self.session.term.set_title(patch.title, patch.danger)
    end
    if kind == "list" and patch and patch.marks then
      self.session.marked = vim.deepcopy(patch.marks)
    end
    self.session:patch(ops)
  elseif self.fallback and self.fallback.reopen then
    self.fallback.reopen()
  end
end

--- Change part of the spec. A list: `{ title, marks = {ids}, cursor = id, sections = { [id] = { rows = rows } } }`;
--- a table or tree: `{ title, rows, sort, marks, cursor }`; tabs: `{ title, active, tabs = { [id] = <that tab's patch> } }`;
--- a form: `{ title, values }`. Raises on a bad patch.
--- @param patch table
function Handle:update(patch)
  self:_apply(self:_ops(patch), patch)
end

--- Replace rows. A list: `set_rows(section_id, rows)`; a table or tree: `set_rows(rows)`; tabs:
--- `set_rows(tab_id, rows)`, or `set_rows(tab_id, section_id, rows)` for a tab that is a list.
--- @param a string|table|nil
--- @param b table|string|nil
--- @param c table|nil
function Handle:set_rows(a, b, c)
  local kind = self.norm.kind or "list"
  if kind == "list" then
    -- a grouped section takes its groups here: set_rows(section, { { id, title, rows }, … })
    local sec = specs.section(self.norm, a)
    return self:update { sections = { [a] = sec and sec.groups and { groups = b } or { rows = b } } }
  elseif kind == "app" or vim.tbl_contains(dialog.KINDS, kind) then
    error(("set_rows: a%s %s has no rows"):format(kind == "app" and "n" or "", kind), 2)
  end
  self:update(pane.rows_patch(self.norm, a, b, c))
end

--- Retitle the window. `h:set_title("Delete?", { danger = true })` draws the title in the danger colour
--- until the next call without `danger`; `h:set_title { danger = true }` changes only the colour.
--- @param text string|{ text: string|nil, danger: boolean|nil }
--- @param opts { danger: boolean|nil }|nil
function Handle:set_title(text, opts)
  local patch = {}
  if type(text) == "table" then
    opts = text
    text = opts.text
  end
  patch.title = text
  if opts and opts.danger ~= nil then
    patch.danger = opts.danger
  elseif text ~= nil and (self.norm.kind or "list") == "app" then
    -- a plain retitle ends the warning, as the app's own `setTitle(text)` does
    patch.danger = false
  end
  self:update(patch)
end

--- The ids of the rows that are marked right now, in the order they were marked: what the user marked
--- with `␣` and what `h:mark` set (the active tab's, in a tabs window). A copy: change it freely. For
--- the moment of a change use `on_marks(marked, ctx)`; `ctx.marked` carries the same list in every
--- callback. The popup fallback has no marking: it answers with the rows that started marked.
--- @return string[]
function Handle:marks()
  local kind = self.norm.kind or "list"
  if kind == "app" or vim.tbl_contains(dialog.KINDS, kind) then
    error(("marks: a%s %s has no rows"):format(kind == "app" and "n" or "", kind), 2)
  end
  local body = kind == "tabs" and pane.body(self.norm) or self.norm
  if body and body.kind == "list" and self.session and kind == "list" then
    return vim.deepcopy(self.session.marked or {})
  end
  if body and body.kind == "list" and not body.marked then
    local out = {}
    for _, s in ipairs(body.sections) do
      if s.rows ~= "loading" then
        for _, r in ipairs(s.rows) do
          if r.marked then
            out[#out + 1] = r.id
          end
        end
      end
    end
    return out
  end
  return vim.deepcopy(body and body.marked or {})
end

--- @param ids string[]
function Handle:mark(ids)
  self:update { marks = ids }
end

--- Move the cursor to the row `id` (the active tab's row in a tabs window).
--- @param id string
function Handle:select(id)
  local kind = self.norm.kind or "list"
  if kind == "app" or vim.tbl_contains(dialog.KINDS, kind) then
    error(("select: a%s %s has no rows"):format(kind == "app" and "n" or "", kind), 2)
  end
  if kind == "tabs" then
    return self:update { tabs = { [self.norm.active] = { cursor = id } } }
  end
  self:update { cursor = id }
end

--- Show another tab of a tabs window.
--- @param id string
function Handle:select_tab(id)
  if self.norm.kind ~= "tabs" then
    error("select_tab: not a tabs window", 2)
  end
  self:update { active = id }
end

--- Put a tab into a tabs window while it is open: `{ id, title, spec }` as in `ui.tabs`, plus `index`
--- (where it goes, default last) and `select = true` (show it). At most 9 tabs.
--- @param tab table
function Handle:add_tab(tab)
  if self.norm.kind ~= "tabs" then
    error("add_tab: not a tabs window", 2)
  end
  self:update { add_tab = tab }
end

--- Take a tab out of a tabs window while it is open. The active tab moves to its right neighbour (else
--- the left); the last tab cannot go.
--- @param id string
function Handle:remove_tab(id)
  if self.norm.kind ~= "tabs" then
    error("remove_tab: not a tabs window", 2)
  end
  self:update { remove_tab = id }
end

--- Send an event to an app: `name` (a non-empty string) and `payload` (JSON data). The app hears it
--- with `useAppEvent(name, fn)`. Before the app has drawn its first frame the events wait and are
--- sent in order. Returns false when the window is not open.
--- @param name string
--- @param payload any
--- @return boolean sent
function Handle:emit(name, payload)
  if self.norm.kind ~= "app" then
    error("emit: only a ui.app window hears events (this one is a " .. (self.norm.kind or "list") .. ")", 2)
  end
  if type(name) ~= "string" or name == "" then
    error("emit: the event name must be a non-empty string, got " .. vim.inspect(name), 2)
  end
  local ok, err = pcall(app.check_data, payload, "payload")
  if not ok then
    error("emit: " .. tostring(err), 2)
  end
  if self.closed then
    return false
  end
  if self.session then
    self.session:emit(name, payload)
    return true
  end
  if self.pending then
    -- still waiting for the binary to build: these are sent once the window opens
    self.early = self.early or {}
    self.early[#self.early + 1] = { name, payload }
    return true
  end
  return false
end

--- Show a one-line loading status above the bottom border while a job runs; `h:idle()` clears it.
--- @param text string
function Handle:busy(text)
  if type(text) ~= "string" then
    error("busy: expected a string, got " .. type(text), 2)
  end
  if self.session then
    self.session:patch { { path = "busy", value = text } }
  elseif self.fallback then
    vim.notify("opentui: " .. text, vim.log.levels.INFO)
  end
end

function Handle:idle()
  if self.session then
    self.session:patch { { path = "busy", value = vim.NIL } }
  end
end

--- @param reason string|nil "quit" (default), "select"
function Handle:close(reason)
  if self.closed then
    return
  end
  if self.session then
    self.session:close(reason)
  elseif self.fallback then
    self.fallback.close(reason)
  else
    -- Still waiting for the binary to build: nothing is open yet.
    self.closed = true
    self.cancelled = true
    self:_forget()
    dialog.cancel(self)
    if self.norm.on_close then
      pcall(self.norm.on_close, reason or "quit")
    end
  end
end

--- @return boolean
function Handle:is_open()
  if self.closed then
    return false
  end
  if self.session then
    return self.session:is_open()
  end
  if self.fallback then
    return self.fallback.is_open()
  end
  return self.pending == true
end

--- Move focus into the window and back into terminal mode, also right after a notice or a confirm
--- closed. Those floats hand focus on by themselves a moment after the call that closed them, so a
--- single `:startinsert` here lost to them (the cursor sat in normal mode, or in another window).
--- The window is taken now, again once the loop has run, and once more after a short wait; each look
--- does nothing when the window already has the cursor in terminal mode.
function Handle:focus()
  local win
  local term = self.session and self.session.term
  if term and (term.float or term.host_float) then
    -- a window stacked on another has no float: the cursor is in the one that draws it
    win = (term.float or term.host_float).win
  elseif self.fallback then
    win = self.fallback.win()
  end
  if not (win and vim.api.nvim_win_is_valid(win)) then
    return
  end
  local terminal = self.session ~= nil
  local function enter()
    if not vim.api.nvim_win_is_valid(win) or (self.closed == true) then
      return
    end
    if vim.api.nvim_get_current_win() ~= win then
      pcall(vim.api.nvim_set_current_win, win)
    end
    if terminal and vim.api.nvim_get_current_win() == win and vim.api.nvim_get_mode().mode ~= "t" then
      vim.cmd "startinsert"
    end
  end
  enter()
  if terminal then
    vim.schedule(enter)
    vim.defer_fn(enter, M.FOCUS_RETRY_MS)
  end
end

--- Give the cursor back to the window it came from, when it is in this one. For a window opened with
--- `modal = false`: the app's own key (an `on_action` of its `keys`) calls this, since the app has the
--- keys while it is focused and the editor has none of them.
function Handle:blur()
  local session = self.session
  if not (session and session:in_float()) then
    return
  end
  local origin = session.origin
  vim.cmd "stopinsert"
  if origin and vim.api.nvim_win_is_valid(origin) then
    pcall(vim.api.nvim_set_current_win, origin)
  else
    pcall(vim.cmd, "wincmd p")
  end
end

function Handle:_forget()
  if M.open_lists[self.norm.id] == self then
    M.open_lists[self.norm.id] = nil
  end
end

--- Move the cursor into an open window: the one with `id`, or with no id the latest app that was
--- opened with `modal = false`. This is `:OpenTUI focus [id]`.
--- @param id string|nil
--- @return boolean ok
--- @return string|nil why
function M.focus(id)
  local h
  if id ~= nil then
    h = M.open_lists[id]
    if not (h and h:is_open()) then
      return false, ('no open window "%s"'):format(id)
    end
  else
    for _, cand in pairs(M.open_lists) do
      if cand.norm.kind == "app" and cand.norm.modal == false and cand:is_open() then
        if not h or (cand.seq or 0) > (h.seq or 0) then
          h = cand
        end
      end
    end
    if not h then
      return false, "no window to focus (an app opened with modal = false is not open)"
    end
  end
  h:focus()
  return true
end

--- Which renderer to use. Pure given the environment it is told about.
--- @param norm table
--- @param env { bin_ok: boolean, can_build: boolean, popup_ok: boolean }
--- @return "opentui"|"popup"|"build" choice ("build": build the binary first, then opentui)
--- @return string|nil why when the choice is popup although opentui was wanted
function M.choose(norm, env)
  if norm.renderer == "popup" then
    return "popup"
  end
  if env.bin_ok then
    return "opentui"
  end
  if env.can_build then
    return "build"
  end
  return "popup", "the binary is missing and cannot be built here (run :OpenTUI build; it needs bun)"
end

local function environment()
  local build = require "opentui.build"
  local cfg = require("opentui.config").get()
  local reason = build.reason()
  return {
    -- A stale binary still works; only a missing one (or one that auto-build will refresh) matters.
    bin_ok = reason == nil or (vim.fn.executable(build.bin()) == 1 and not (cfg.auto_build and not cfg.bin)),
    can_build = cfg.auto_build and not cfg.bin and vim.fn.executable "bun" == 1,
    popup_ok = (require("opentui.term").popup_check()),
  }
end

local seq = 0
--- Windows are numbered as they open, so `ui.focus()` knows the latest.
--- @return integer
local function next_seq()
  seq = seq + 1
  return seq
end

--- The normal-mode map of an app's `focus_key`: it focuses the window (`h:focus()`). Returns the
--- function that removes it again, which leaves a map the user or a newer window put there alone.
--- @param h table
--- @return fun() unmap
local function map_focus_key(h)
  local key = h.norm.focus_key
  if not key then
    return function() end
  end
  local function run()
    h:focus()
  end
  vim.keymap.set("n", key, run, { desc = "opentui: focus " .. (h.norm.title or h.norm.id), silent = true })
  return function()
    local now = vim.fn.maparg(key, "n", false, true)
    if type(now) == "table" and now.callback == run then
      pcall(vim.keymap.del, "n", key)
    end
  end
end

local function open_opentui(h)
  local launch, parent = M.launch, nil
  if h.parent then
    -- stacked on a window of the same editor: drawn inside that window's process, not in one of its own
    parent = require("opentui.child").resolve(h.parent)
    if parent and require("opentui.child").stackable(h.norm) then
      launch = require("opentui.child").launcher(parent)
    else
      parent = nil
    end
  end
  local ok, session = pcall(require("opentui.session").new, h.norm, { launch = launch, parent = parent })
  if not ok then
    notify("cannot open the window: " .. tostring(session), vim.log.levels.ERROR)
    h.closed = true
    h:_forget()
    dialog.cancel(h)
    return
  end
  session.api = h
  h.seq = next_seq()
  local unmap = map_focus_key(h)
  session.on_closed = function()
    h.closed = true
    h:_forget()
    unmap()
  end
  h.session = session
  for _, e in ipairs(h.early or {}) do
    session:emit(e[1], e[2])
  end
  h.early = nil
end

local function open_popup(h)
  local ok_popup, why = require("opentui.term").popup_check()
  if not ok_popup then
    notify("cannot open the window. " .. why, vim.log.levels.ERROR)
    h.closed = true
    h:_forget()
    dialog.cancel(h)
    return
  end
  local fb = require("opentui.fallback").open(h.norm, h, function()
    h.closed = true
    h:_forget()
  end)
  if not fb then
    h.closed = true
    h:_forget()
    dialog.cancel(h)
    return
  end
  h.fallback = fb
end

--- `parent` is not part of a window's spec: it says where the window is drawn. `true` is "over the OpenTUI
--- window that has the cursor", a handle is "over that window". Returns the spec without it, and it.
--- @param spec any
--- @return any spec, table|boolean|nil parent
local function split_parent(spec)
  if type(spec) ~= "table" or spec.parent == nil then
    return spec, nil
  end
  local p = spec.parent
  if p ~= true and p ~= false and type(p) ~= "table" then
    error("parent: expected true, false or a window handle, got " .. type(p), 3)
  end
  local plain = vim.tbl_extend("force", {}, spec)
  plain.parent = nil
  return plain, p or nil
end

--- Open (or refocus, or replace) the window for a normalised spec of any kind.
--- @param norm table
--- @return table handle
local function open_norm(norm, parent)
  local existing = M.open_lists[norm.id]
  if existing and existing:is_open() then
    if vim.deep_equal(M.wire(existing.norm), M.wire(norm)) then
      -- a window that is not modal never takes the cursor, not even when it is asked for again
      if existing.norm.modal ~= false then
        existing:focus()
      end
      return existing
    end
    existing:close "replaced"
  end
  local h = setmetatable({ norm = norm, parent = parent }, Handle)
  M.open_lists[norm.id] = h
  local choice, why = M.choose(norm, environment())
  if norm.kind == "app" and choice == "popup" then
    -- An app is TypeScript: there is nothing to draw it with when the binary is missing.
    notify(("cannot open the app %q: %s"):format(norm.id, why or "it needs the opentui binary"), vim.log.levels.ERROR)
    h.closed = true
    h:_forget()
    if norm.on_close then
      pcall(norm.on_close, "error")
    end
    return h
  end
  if why then
    notify(("using the popup renderer: %s"):format(why))
  end
  if choice == "opentui" then
    open_opentui(h)
  elseif choice == "build" then
    h.pending = true
    require("opentui.build").ensure(function(ok)
      h.pending = false
      if h.cancelled then
        return
      end
      if ok then
        open_opentui(h)
      elseif norm.kind == "app" then
        notify(("cannot open the app %q: the binary could not be built"):format(norm.id), vim.log.levels.ERROR)
        h.closed = true
        h:_forget()
        if norm.on_close then
          pcall(norm.on_close, "error")
        end
      else
        notify "using the popup renderer: the binary could not be built"
        open_popup(h)
      end
    end)
  else
    open_popup(h)
  end
  return h
end

--- The wire form of a normalised spec of any kind (what `mount` carries).
--- @param norm table
--- @return table
function M.wire(norm)
  local kind = norm.kind or "list"
  if kind == "list" then
    return specs.wire(norm)
  elseif kind == "app" then
    return app.wire(norm)
  elseif vim.tbl_contains(dialog.KINDS, kind) then
    return dialog.wire(norm)
  end
  return pane.wire(norm)
end

--- A window of sections and rows. See the file header and the README for the fields.
--- @param spec table
--- @return table handle
function M.list(spec)
  local plain, parent = split_parent(spec)
  return open_norm(specs.normalize(plain), parent)
end

--- Rows in columns, sortable with `s`. `columns = { { id, title, width, align } }`, rows `{ id, cells = { [column id] = text } }`.
--- @param spec table
--- @return table handle
function M.table(spec)
  local plain, parent = split_parent(spec)
  return open_norm(pane.normalize("table", plain), parent)
end

--- Nested rows with `children`; a node with `lazy = true` is filled by `on_expand(node, cb)`.
--- @param spec table
--- @return table handle
function M.tree(spec)
  local plain, parent = split_parent(spec)
  return open_norm(pane.normalize("tree", plain), parent)
end

--- A list of rows with a preview pane that is always there, fed by `on_preview(row, cb)`.
--- @param spec table
--- @return table handle
function M.preview(spec)
  local plain, parent = split_parent(spec)
  return open_norm(pane.normalize("preview", plain), parent)
end

--- Tabs over lists, tables and trees: `tabs = { { id, title, spec } }`, switched with 1-9, `[` and `]`.
--- @param spec table
--- @return table handle
function M.tabs(spec)
  local plain, parent = split_parent(spec)
  return open_norm(pane.normalize("tabs", plain), parent)
end

--- A plugin's own screen: `entry` is a `.tsx` file that exports a component taking the `args`
--- object; `handlers` are the only Lua functions it can call; `h:emit(name, payload)` sends it an
--- event. Apps have no popup fallback: without the binary the window does not open and says why.
--- See docs/first-window.md.
--- @param spec { id: string, title: string|nil, entry: string, args: table|nil, handlers: table<string, function>|nil, on_close: fun(reason: string)|nil, width: number|nil, height: number|nil }
--- @return table handle
function M.app(spec)
  return open_norm(app.normalize(spec))
end

--- A question with a few choices. `spec.on_choice(key)` gets the key of the choice, or nil when
--- the dialog was cancelled. `ui.confirm.sync(spec)` blocks and returns the same.
--- @param spec table
--- @return table handle
local function confirm(spec)
  local plain, parent = split_parent(spec)
  return open_norm(dialog.normalize("confirm", plain), parent)
end

--- Whether anyone can see and answer a window: a UI is attached. Tests replace it with one that
--- says yes so `confirm.sync` waits for a scripted answer in headless Neovim.
--- @type fun(): boolean
M.has_ui = function()
  return #vim.api.nvim_list_uis() > 0
end

--- How a key that Neovim reports by name reaches a terminal job.
local TERM_KEYS = {
  ["<Up>"] = "\27[A",
  ["<Down>"] = "\27[B",
  ["<Right>"] = "\27[C",
  ["<Left>"] = "\27[D",
  ["<S-Up>"] = "\27[1;2A",
  ["<S-Down>"] = "\27[1;2B",
  ["<Home>"] = "\27[H",
  ["<End>"] = "\27[F",
  ["<PageUp>"] = "\27[5~",
  ["<PageDown>"] = "\27[6~",
  ["<Del>"] = "\27[3~",
  ["<BS>"] = "\127",
  ["<S-Tab>"] = "\27[Z",
}

--- One round of the wait: show what changed on screen, then hand the keys the user typed to the
--- window. Inside a mapping or `:lua` Neovim's own loop does neither (it only runs again once the
--- call returns), so a blocking caller has to. A window in the terminal gets the bytes sent to its
--- job; the popup fallback gets them as typed keys.
--- @param h table the confirm's handle
local function pump(h)
  -- No UI (headless): there is no screen to redraw and no keyboard to read; reading one crashed
  -- Neovim 0.12 (getcharstr with nothing attached).
  if #vim.api.nvim_list_uis() == 0 then
    return
  end
  vim.cmd "redraw"
  while true do
    local ok, c = pcall(vim.fn.getcharstr, 0)
    if not ok or c == nil or c == "" then
      return
    end
    -- C-c does nothing in these windows (house rule): not forwarded, and the wait goes on.
    if c ~= "\3" then
      local session = h.session
      local float = session and session.term and (session.term.float or session.term.host_float)
      if float and vim.api.nvim_buf_is_valid(float.buf) then
        local bytes = c
        if c:byte(1) == 0x80 then
          -- a key Neovim names (arrows, F-keys, mouse): the ones a terminal knows, nothing else
          bytes = TERM_KEYS[vim.fn.keytrans(c)]
        end
        local chan = vim.bo[float.buf].channel
        if bytes and chan and chan > 0 then
          pcall(vim.api.nvim_chan_send, chan, bytes)
        end
      elseif h.fallback then
        pcall(vim.api.nvim_feedkeys, c, "tx", false)
      end
    end
  end
end

--- Block until the confirm is answered; returns the key, nil when cancelled. The window is drawn
--- and answers keys while this waits, also when it is called from a mapping or `:lua` (where the
--- screen is otherwise only redrawn after the call returns). `C-c` does nothing, as everywhere in
--- these windows: `q` and `Esc` cancel. With no UI attached (headless, a script, CI) nobody can
--- answer, so it does not wait and opens nothing: the answer is the key of the choice marked
--- `default` (nil when none is), also passed to `on_choice`.
--- @param spec table
--- @return string|nil
local function confirm_sync(spec)
  if type(spec) ~= "table" then
    error("spec: expected a table, got " .. type(spec), 2)
  end
  local done, result = false, nil
  local copy = vim.tbl_extend("force", spec, {
    on_choice = function(key)
      done, result = true, key
      if spec.on_choice then
        spec.on_choice(key)
      end
    end,
  })
  if not M.has_ui() then
    local norm = dialog.normalize("confirm", copy)
    local key
    for _, c in ipairs(norm.choices) do
      if c.default then
        key = c.key
      end
    end
    copy.on_choice(key)
    return key
  end
  local mode = vim.fn.mode()
  local h = confirm(copy)
  -- A window that never opened (a bad build, no popup.nvim) has already said why and answers nil.
  if not done and not h:is_open() then
    return nil
  end
  while not done do
    local finished = vim.wait(25, function()
      return done
    end, 5)
    if finished then
      break
    end
    -- why == -2 is a C-c: vim.wait has consumed it, and C-c does nothing here, so wait on.
    pump(h)
  end
  -- term.open asked for insert mode; the caller was in `mode` and the window is gone.
  if not mode:find "^[itR]" then
    vim.cmd "stopinsert"
  end
  return result
end

--- A quick question: `ui.confirm.yn("Delete 3 files?", function(choice) end, opts)`. The choice is
--- `"y"`, `"n"` or nil (Esc, q, closed); the default is No. `ync` adds `"c"` (cancel). `message`
--- is a string or a list of lines; `opts` takes the fields of `ui.confirm` except `choices`,
--- `lines` and `on_choice` (so `level`, `title`, `id`, `keys`, `width` …).
--- @param message string|string[]
--- @param on_choice fun(choice: string|nil)|nil
--- @param opts table|nil
--- @param with_cancel boolean
--- @return table handle
local function quick(message, on_choice, opts, with_cancel)
  opts = opts or {}
  if type(opts) ~= "table" then
    error("opts: expected a table, got " .. type(opts), 3)
  end
  for _, k in ipairs { "choices", "lines", "on_choice" } do
    if opts[k] ~= nil then
      error(("opts.%s: not an option of confirm.%s (it sets its own)"):format(k, with_cancel and "ync" or "yn"), 3)
    end
  end
  if type(message) == "string" then
    message = vim.split(message, "\n", { plain = true })
  end
  if type(message) ~= "table" then
    error("message: expected a string or a list of strings, got " .. type(message), 3)
  end
  local choices = {
    { key = "y", label = "yes" },
    { key = "n", label = "no", default = true },
  }
  if with_cancel then
    choices[#choices + 1] = { key = "c", label = "cancel" }
  end
  local spec = vim.tbl_extend("force", { title = "Confirm", fold_case = true }, opts, {
    lines = message,
    choices = choices,
    on_choice = on_choice,
  })
  return confirm(spec)
end

M.confirm = setmetatable({
  sync = confirm_sync,
  yn = function(message, on_choice, opts)
    return quick(message, on_choice, opts, false)
  end,
  ync = function(message, on_choice, opts)
    return quick(message, on_choice, opts, true)
  end,
}, {
  __call = function(_, spec)
    return confirm(spec)
  end,
})

--- One line of text. `spec.on_submit(text)` gets the text, or nil when cancelled.
--- @param spec table
--- @return table handle
function M.input(spec)
  local plain, parent = split_parent(spec)
  return open_norm(dialog.normalize("input", plain), parent)
end

--- A few settings. `spec.on_submit(values)` gets `{ [field id] = value }`; `spec.on_change(id, value)`
--- hears every change.
--- @param spec table
--- @return table handle
function M.form(spec)
  local plain, parent = split_parent(spec)
  return open_norm(dialog.normalize("form", plain), parent)
end

--- A message that goes by on its own (see opentui.notify).
--- @param lines string|string[]
--- @param opts { level: string|nil, timeout_ms: integer|nil, position: string|nil }|nil
--- @return { win: integer, close: fun(), is_open: fun(): boolean }
function M.toast(lines, opts)
  return require("opentui.notify").toast(lines, opts)
end

--- A message to read: it stays until the cursor moves, or with `wait = true` until ⏎.
--- @param lines string|string[]
--- @param opts { level: string|nil, title: string|nil, wait: boolean|nil }|nil
--- @return table handle
function M.notice(lines, opts)
  return require("opentui.notify").notice(lines, opts)
end

return M
