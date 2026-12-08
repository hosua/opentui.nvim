--- The scripted peer shared by the fake-host specs: replaces the launcher, the wire and the
--- channel check with recorders, so the real session, rpc and dialog code run without a process.
local ui = require "opentui.ui"
local rpc = require "opentui.rpc"
local session_mod = require "opentui.session"
local float = require "popup.float"

local M = {}

--- Install the fakes; returns the record and a `done()` that restores everything.
function M.rig()
  local rec = { sent = {}, legends = {}, titles = {}, resizes = {}, launched = 0, mismatch = 0, notices = {} }
  local saved = {
    launch = ui.launch,
    transport = rpc.transport,
    check = session_mod.check_chan,
    mismatch = session_mod.on_mismatch,
    grace = session_mod.CLOSE_GRACE,
    notify = vim.notify,
    choose = ui.choose,
    has_ui = ui.has_ui,
  }
  ui.launch = function(opts)
    rec.launched = rec.launched + 1
    rec.opts = opts
    local f = float.open {
      rect = { row = 1, col = 1, width = 40, height = 10 },
      title = " fake ",
      filetype = "opentui",
      -- as opentui.term: a window that is not modal does not take the cursor
      enter = opts.modal ~= false,
    }
    rec.float = f
    rec.exit = function(code)
      opts.on_exit(code or 0, {})
    end
    return {
      float = f,
      job = 0,
      set_legend = function(items, drop)
        rec.legends[#rec.legends + 1] = { items = items, drop = drop }
      end,
      set_title = function(t, danger)
        if t ~= nil then
          rec.titles[#rec.titles + 1] = t
        end
        -- the danger flag as the host last heard it (nil = never set)
        if danger ~= nil then
          rec.title_danger = danger
        end
      end,
      resize = function(w, h)
        rec.resizes[#rec.resizes + 1] = { w, h }
      end,
      size = function()
        return 40, 10
      end,
      stop = function()
        rec.stopped = (rec.stopped or 0) + 1
      end,
      close_float = function()
        float.close(f)
      end,
    }
  end
  rpc.transport = function(chan, env)
    rec.sent[#rec.sent + 1] = { chan = chan, env = env }
  end
  session_mod.check_chan = function(chan)
    return chan == 5
  end
  session_mod.on_mismatch = function()
    rec.mismatch = rec.mismatch + 1
  end
  session_mod.CLOSE_GRACE = 30
  vim.notify = function(msg, level)
    rec.notices[#rec.notices + 1] = { msg = msg, level = level }
  end
  -- A fake host stands for a UI: confirm.sync waits for the scripted answer instead of answering
  -- the default at once (that is the headless behaviour, tested in confirm_sync_headless_spec).
  ui.has_ui = function()
    return true
  end
  -- Run the real renderer choice on a machine without the binary too.
  ui.choose = function()
    return "opentui"
  end
  function rec.done()
    session_mod.reset()
    -- a window that closed asked for a heap trim: a timer no other spec counts on
    require("opentui.heap").cancel()
    ui.launch, rpc.transport, session_mod.check_chan = saved.launch, saved.transport, saved.check
    session_mod.on_mismatch, session_mod.CLOSE_GRACE, vim.notify, ui.choose =
      saved.mismatch, saved.grace, saved.notify, saved.choose
    ui.has_ui = saved.has_ui
    ui.open_lists = {}
  end
  --- A message from the binary, through the real dispatch.
  function rec.peer(session_id, name, payload)
    return rpc.dispatch { v = 1, session = session_id, name = name, payload = payload }
  end
  function rec.sent_names()
    return vim.tbl_map(function(s)
      return s.env.name
    end, rec.sent)
  end
  function rec.last(name)
    for i = #rec.sent, 1, -1 do
      if rec.sent[i].env.name == name then
        return rec.sent[i].env
      end
    end
  end
  return rec
end

function M.snapshot()
  return {
    wins = #vim.api.nvim_list_wins(),
    bufs = #vim.tbl_filter(function(b)
      return vim.api.nvim_buf_is_loaded(b)
    end, vim.api.nvim_list_bufs()),
    autocmds = #vim.api.nvim_get_autocmds {},
    sessions = session_mod.count(),
  }
end

return M
