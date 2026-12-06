--- Full takeover of Neovim's messages and its command line, drawn with popup.nvim floats.
--- Off by default: `require("opentui").setup { messages = { enabled = true } }` or `:OpenTUI messages on`.
--- The design is design/docs/11-messages.md; the findings behind it are design/spikes/messages-0.12.6.md.
---
--- The ground rules, each one learnt from a failure of the spike:
---   * every event is applied to a pure model (opentui.messages.model) inside the callback, then ONE
---     scheduled flush per tick draws it, so 1000 echos cost one draw;
---   * a message that waits for a key is flipped to "gone" synchronously inside `vim.on_key`, because
---     `vim.schedule` does not run while typeahead is pending;
---   * the callback, the flush and the redraw run under `pcall`: the first error detaches, so Neovim's
---     built-in messages are back at once, and the message that was lost is echoed again;
---   * nothing is written to a window whose content did not change (opentui.messages.draw).
local model = require "opentui.messages.model"
local draw = require "opentui.messages.draw"

local M = {}

M.PIN = model.PIN

local NS = vim.api.nvim_create_namespace "opentui.messages"
local KEYNS = vim.api.nvim_create_namespace "opentui.messages.keys"

--- @type table|nil the model while attached
M.state = nil
M.attached = false
--- How often the takeover detached (after a failure or on request) and why last.
M.detaches = 0
M.last_detach = nil
--- Why the last attach was refused.
M.refused = nil

-- Seams the specs replace: the real `vim.ui_attach`, whether a UI is attached, the screen flush.
M._ui_attach = vim.ui_attach
M._ui_detach = vim.ui_detach
M._has_ui = function()
  return #vim.api.nvim_list_uis() > 0
end
--- `at` is where the cursor belongs (a cmdline or prompt float): the terminal cursor moves there.
M._redraw = function(at)
  if vim.api.nvim__redraw then
    if at and vim.api.nvim_win_is_valid(at.win) then
      pcall(vim.api.nvim_win_set_cursor, at.win, { at.row, at.col })
      return vim.api.nvim__redraw { win = at.win, cursor = true, flush = true }
    end
    return vim.api.nvim__redraw { flush = true }
  end
  vim.cmd.redraw()
end
--- Answers Neovim's hit-enter prompt (the seam the specs replace).
M._input = function(keys)
  return vim.api.nvim_input(keys)
end
--- Fault injection for the specs: "callback", "draw" or "redraw".
M._fault = nil

local saved_cmdheight
local ttl_timer
local hl_names = {}
local keys_on = false
--- Something showed that the takeover may not know how to leave: kept for the re-emit on detach.
local last_msg

--- @return OpenTUIMsgEnv
--- Whether a statusline row sits right above the message area (`laststatus` 2 or 3, or 1 with a split).
local function has_statusline()
  local ls = vim.o.laststatus
  if ls >= 2 then
    return true
  end
  if ls == 0 then
    return false
  end
  local n = 0
  for _, w in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
    if vim.api.nvim_win_get_config(w).relative == "" then
      n = n + 1
    end
  end
  return n > 1
end

--- @return OpenTUIMsgEnv
local function read_env()
  return {
    lines = vim.o.lines,
    columns = vim.o.columns,
    cmdheight = vim.o.cmdheight,
    laststatus = vim.o.laststatus,
    statusline = has_statusline(),
  }
end

--- The pager went away: its note goes with it.
local function pager_closed(st)
  st.pager_open = false
  st.pager_note = nil
end

local function cfg()
  return require("opentui.config").get().messages
end

--- The two toggles the model reads (`rules.error_modal`, `rules.dialog_takeover`).
local function model_rules()
  local r = require("opentui.settings").get()
  return { error_modal = r.error_modal ~= false, dialog_takeover = r.dialog_takeover ~= false }
end

local function hlname(id)
  local n = hl_names[id]
  if n == nil then
    local ok, name = pcall(vim.fn.synIDattr, id, "name")
    n = ok and name ~= "" and name or false
    hl_names[id] = n
  end
  return n or nil
end

-- ── who may attach ────────────────────────────────────────────────────────────

--- Whether Neovim's built-in `ui2` is on: its `nvim.ui2` autocmd group exists (it does not before the
--- module loads, and `package.loaded` is true after a plain `require`).
--- @return boolean
function M.ui2_enabled()
  local ok, acs = pcall(vim.api.nvim_get_autocmds, { group = "nvim.ui2" })
  return ok and #acs > 0
end

--- Another consumer of `ext_messages` that is known by name (no API lists them).
--- @return string|nil name
function M.other_consumer()
  if package.loaded["noice"] then
    return "noice.nvim"
  end
  for name in pairs(vim.api.nvim_get_namespaces()) do
    if name:match "^noice" then
      return "noice.nvim"
    end
  end
  local ok, groups = pcall(vim.api.nvim_get_autocmds, { group = "noice" })
  if ok and #groups > 0 then
    return "noice.nvim"
  end
  return nil
end

--- @return boolean ok, string|nil why not
function M.can_attach()
  if not M._has_ui() then
    return false, "no UI is attached (headless): messages keep going to stdout"
  end
  if vim.g.vscode then
    return false, "running inside VS Code"
  end
  if M.ui2_enabled() then
    return false, "Neovim's built-in ui2 is enabled; two consumers would draw every message twice"
  end
  local other = M.other_consumer()
  if other then
    return false, other .. " is loaded; two consumers would draw every message twice"
  end
  return true
end

-- ── the draw ──────────────────────────────────────────────────────────────────

local function stop_ttl()
  if ttl_timer then
    ttl_timer:stop()
    ttl_timer:close()
    ttl_timer = nil
  end
end

local function arm_ttl(st)
  stop_ttl()
  local plain = false
  for _, m in ipairs(st.msgs) do
    if not m.modal then
      plain = true
    end
  end
  local ms = cfg().timeout_ms
  if not plain or not ms or ms <= 0 then
    return
  end
  local armed = st.seq
  ttl_timer = vim.uv.new_timer()
  ttl_timer:start(
    ms,
    0,
    vim.schedule_wrap(function()
      stop_ttl()
      if M.state == st and st.seq == armed and not model.is_modal(st) and not model.active_cmd(st) then
        st.msgs = {}
        M.flush()
      end
    end)
  )
end

local function open_history(st)
  local req = st.history_req
  st.history_req = nil
  local rows, texts = {}, {}
  for i, e in ipairs(req.entries) do
    local text = (model.clean(model.flat(e[2])):gsub("[\r\n]+$", ""))
    texts[i] = text
    rows[#rows + 1] = {
      id = tostring(i),
      label = (text:gsub("\n.*", " …")),
      hint = e[1] ~= "" and e[1] or nil,
    }
  end
  local ui = require "opentui.ui"
  if #rows == 0 then
    ui.toast({ "No messages" }, { level = "info" })
    return
  end
  local h
  h = ui.list {
    id = "opentui.messages.history",
    title = "Messages",
    search = "filter",
    select_desc = "read",
    sections = { { id = "history", title = "history", rows = rows } },
    on_select = function(row)
      local text = texts[tonumber(row.id)] or ""
      vim.schedule(function()
        if h then
          h:close()
        end
        local seg = {}
        for _, l in ipairs(vim.split(text, "\n", { plain = true })) do
          seg[#seg + 1] = { { text = l } }
        end
        st.pager_open = true
        draw.open_pager({ title = "Message", level = "plain", rows = seg }, model, function()
          pager_closed(st)
        end)
      end)
    end,
  }
end

--- One scheduled flush: resolve, toast, lay out, write the windows that changed.
local function do_flush(st)
  if M._fault == "draw" then
    error "injected draw fault"
  end
  st.env = read_env()
  model.prepare(st, hlname)
  if #st.toasts > 0 then
    local ui = require "opentui.ui"
    local toasts = st.toasts
    st.toasts = {}
    for _, t in ipairs(toasts) do
      ui.toast(vim.split(t, "\n", { plain = true }), {
        level = "warn",
        timeout_ms = cfg().timeout_ms,
        position = "bottom_right",
        close_on_activity = false,
      })
    end
  end
  if #st.danger_toasts > 0 then
    local ui = require "opentui.ui"
    local list = st.danger_toasts
    st.danger_toasts = {}
    for _, t in ipairs(list) do
      ui.toast(vim.split(t, "\n", { plain = true }), {
        level = "danger",
        timeout_ms = cfg().timeout_ms > 0 and cfg().timeout_ms or nil,
        position = "bottom_right",
        close_on_activity = false,
      })
    end
  end
  local layers, pager = model.layers(st)
  if pager then
    model.dismiss(st)
    st.pager_open = true
    draw.open_pager(pager, model, function()
      pager_closed(st)
    end)
  end
  if st.history_req then
    open_history(st)
  end
  local changed = draw.sync(layers)
  draw.pager_note(st.pager_note)
  arm_ttl(st)
  model.end_tick(st)
  if changed and (next(st.cmds) ~= nil or model.has_prompt(st)) then
    -- floats opened while Neovim waits inside a prompt or the cmdline are not painted until a flush
    if M._fault == "redraw" then
      error "injected redraw fault"
    end
    M._redraw(draw.cursor_target())
  end
  if model.answer_hit(st) then
    -- Neovim waits in its own (invisible) hit-enter prompt, in a mode ("r?") that statuslines show as
    -- CONFIRM. What waits is drawn above; answer Neovim's prompt, and the next key dismisses the float.
    st.hit_fed_key = true
    pcall(M._input, vim.keycode "<CR>")
  end
end

--- Draw what the events since the last flush changed. Public for the specs; the callback schedules it.
function M.flush()
  local st = M.state
  if not st or not M.attached then
    return
  end
  st.flush_pending = false
  local ok, err = pcall(do_flush, st)
  if not ok then
    M.detach("draw failed: " .. tostring(err), { failure = true })
  end
end

local function schedule_flush(st)
  if not st.flush_pending then
    st.flush_pending = true
    vim.schedule(M.flush)
  end
end

-- ── the callback ──────────────────────────────────────────────────────────────

local function on_event(ev, ...)
  local st = M.state
  if not st then
    return
  end
  if ev == "msg_show" then
    local kind, content = ...
    last_msg = { kind = kind, content = content }
  end
  if M._fault == "callback" and ev == "msg_show" then
    error "injected callback fault"
  end
  if model.apply(st, ev, ...) then
    schedule_flush(st)
  end
end

local function callback(ev, ...)
  local ok, err = pcall(on_event, ev, ...)
  if not ok then
    local failed = last_msg
    vim.schedule(function()
      M.detach("callback failed: " .. tostring(err), { failure = true, reemit = failed })
    end)
  end
end

-- ── dismissal: any key closes a waiting message and still acts ───────────────────

local function on_key(key, typed)
  local st = M.state
  if not st or not M.attached then
    return
  end
  local ok, res = pcall(function()
    local t = (typed ~= nil and typed ~= "") and typed or key
    if st.hit_fed_key and t == "\r" then
      -- our own answer to Neovim's hit-enter prompt: it is not the user's key
      st.hit_fed_key = false
      if model.hit_open(st) then
        return nil
      end
      return ""
    end
    if st.pager_note then
      st.pager_note = nil
      vim.schedule(M.flush)
    end
    -- a key that reaches Neovim's own hit-enter prompt answers it (⏎ and ␣ are its own to swallow)
    local waited = model.answer_hit(st)
    if not model.is_modal(st) or model.has_prompt(st) then
      return nil
    end
    -- flipped here, not in a scheduled callback: a pasted or typed-ahead key must see it
    model.dismiss(st)
    vim.schedule(M.flush)
    if not waited and (t == "\r" or t == " ") then
      return ""
    end
    return nil
  end)
  if not ok then
    -- an error removes the on_key callback: say so and put the takeover down
    vim.schedule(function()
      M.detach("on_key failed: " .. tostring(res), { failure = true })
    end)
    return nil
  end
  return res
end

-- ── attach / detach ───────────────────────────────────────────────────────────

--- Start the takeover. Refuses (and says why in `M.refused`) when headless, in VS Code, beside ui2 or
--- another consumer.
--- @param o { replay: boolean|nil }|nil `replay`: show what was said before the attach, once
--- @return boolean attached, string|nil why
function M.attach(o)
  o = o or {}
  if M.attached then
    return true
  end
  if not require("opentui.settings").takeover_wanted() then
    -- error_modal and dialog_takeover both off: nothing for the takeover to draw, so it never attaches
    M.refused = "rules.error_modal and rules.dialog_takeover are both off"
    return false, M.refused
  end
  local ok, why = M.can_attach()
  if not ok then
    M.refused = why
    return false, why
  end
  M.refused = nil
  require("opentui.theme").resolve()
  M.state = model.new(read_env(), model_rules())
  M.attached = true
  if o.replay then
    -- messages sent before the attach went to Neovim's own handling: show what it would have shown
    local rok, out = pcall(vim.api.nvim_exec2, "messages", { output = true })
    local text = rok and vim.trim(out.output or "") or ""
    if text ~= "" and text ~= "No messages" then
      model.apply(M.state, "msg_show", "replay", { { 0, text, 0 } }, false, false, false)
      schedule_flush(M.state)
    end
  end
  hl_names = {}
  saved_cmdheight = vim.o.cmdheight
  local opts = { ext_messages = true }
  if type(cfg().set_cmdheight) == "boolean" then
    opts.set_cmdheight = cfg().set_cmdheight
  end
  local aok, aerr = pcall(M._ui_attach, NS, opts, callback)
  if not aok then
    M.attached, M.state = false, nil
    M.refused = "vim.ui_attach failed: " .. tostring(aerr)
    return false, M.refused
  end
  if not keys_on then
    vim.on_key(on_key, KEYNS)
    keys_on = true
  end
  M.unsubscribe = require("opentui.theme").subscribe(function()
    require("opentui.theme").resolve()
    draw.invalidate()
    if M.state then
      schedule_flush(M.state)
    end
  end)
  vim.api.nvim_create_autocmd("VimResized", {
    group = vim.api.nvim_create_augroup("opentui_messages", { clear = true }),
    callback = function()
      if M.state then
        schedule_flush(M.state)
      end
    end,
  })
  return true
end

--- Stop the takeover and give the messages back to Neovim.
--- @param reason string|nil
--- @param o { failure: boolean|nil, reemit: table|nil }|nil
function M.detach(reason, o)
  o = o or {}
  if not M.attached then
    return
  end
  local st = M.state
  M.attached, M.state = false, nil
  pcall(M._ui_detach, NS)
  if keys_on then
    pcall(vim.on_key, nil, KEYNS)
    keys_on = false
  end
  stop_ttl()
  if M.unsubscribe then
    M.unsubscribe()
    M.unsubscribe = nil
  end
  pcall(vim.api.nvim_del_augroup_by_name, "opentui_messages")
  pcall(draw.close_all)
  M.detaches = M.detaches + 1
  M.last_detach = reason or "requested"
  if saved_cmdheight and vim.o.cmdheight ~= saved_cmdheight then
    pcall(function()
      vim.o.cmdheight = saved_cmdheight
    end)
  end
  if o.failure then
    -- the message that could not be drawn, and a prompt that is waiting, must not vanish
    local function echo(chunks, err)
      pcall(vim.api.nvim_echo, chunks, true, { err = err })
    end
    -- the notice first, so what the user was waiting for is what stays on the screen
    echo({ { "opentui: message takeover off after an error (:checkhealth opentui)" } }, false)
    local pending = o.reemit
    if pending and pending.content then
      local chunks = {}
      for _, c in ipairs(pending.content) do
        local name = c[3] and c[3] ~= 0 and hlname(c[3]) or nil
        chunks[#chunks + 1] = { model.clean(c[2] or ""), name }
      end
      echo(chunks, model.ERROR_KINDS[pending.kind] == true)
    end
    local cmd = st and model.active_cmd(st)
    if cmd and cmd.prompt ~= "" then
      echo({ { cmd.prompt .. cmd.text } }, false)
    elseif st and st.prompt_q then
      echo({ { st.prompt_q.raw } }, false)
    end
  end
  last_msg = nil
end

-- ── the public switches ───────────────────────────────────────────────────────

--- Called by `opentui.setup` when `messages.enabled`. Attaches now, or when the UI starts.
--- Nothing happens (no `vim.ui_attach`, no autocmd) while both `error_modal` and `dialog_takeover` are off.
function M.setup()
  if not cfg().enabled or not require("opentui.settings").takeover_wanted() then
    return
  end
  if M._has_ui() then
    M.attach { replay = vim.v.vim_did_enter == 0 }
    return
  end
  -- no UI yet: attach when one connects (never, when headless)
  M.refused = select(2, M.can_attach())
  vim.api.nvim_create_autocmd("UIEnter", {
    group = vim.api.nvim_create_augroup("opentui_messages_start", { clear = true }),
    once = true,
    callback = function()
      if cfg().enabled then
        M.attach { replay = vim.v.vim_did_enter == 0 }
      end
    end,
  })
end

--- A rule changed (`:OpenTUI settings`): re-read the two toggles, attach or detach as they ask, and draw
--- the colours again.
function M.rules_changed()
  draw.invalidate()
  local wanted = cfg().enabled and require("opentui.settings").takeover_wanted()
  if M.attached and not wanted then
    M.detach "both rules.error_modal and rules.dialog_takeover are off"
    return
  end
  if not M.attached and wanted then
    M.setup()
    return
  end
  if M.state then
    M.state.rules = model_rules()
    schedule_flush(M.state)
  end
end

--- `:OpenTUI messages on`
--- @return boolean ok, string|nil why
function M.enable()
  cfg().enabled = true
  return M.attach()
end

--- `:OpenTUI messages off`
function M.disable()
  cfg().enabled = false
  M.detach "switched off"
end

--- One line for `:OpenTUI messages status` and the health check.
--- @return string
function M.status()
  if M.attached then
    return ("attached (detached %d time(s) before)"):format(M.detaches)
  end
  return ("off%s%s"):format(
    M.refused and (": " .. M.refused) or "",
    M.last_detach and ("; last detach: " .. M.last_detach) or ""
  )
end

return M
