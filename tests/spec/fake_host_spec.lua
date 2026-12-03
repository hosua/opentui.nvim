--- A scripted peer stands in for the binary: it replays hello, event and closing through the real
--- `opentui.rpc.dispatch` path (the one `nvim_exec_lua` takes), and records what Lua sends back
--- through the real `rpc.send`. No process is started. Covers callbacks, patches, close,
--- the refusals, and that teardown leaves no autocmd, buffer, window or session behind.
local ui = require "opentui.ui"
local rpc = require "opentui.rpc"
local session_mod = require "opentui.session"
local schema_lib = require "schema"
local root = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h:h:h")
local schema = schema_lib.load(root)
local float = require "popup.float"

local function spec(extra)
  return vim.tbl_extend("force", {
    id = "fake.list",
    title = "Fake",
    multi = true,
    search = true,
    sections = {
      {
        id = "a",
        title = "A",
        rows = {
          { id = "r1", label = "one", data = { payload = "kept in lua" } },
          { id = "r2", label = "two" },
        },
      },
      { id = "b", title = "B", rows = {} },
    },
    keys = { { key = "t", desc = "tag", action = "tag", priority = 2 } },
  }, extra or {})
end

--- Install the fakes; returns the record and a `done()` that restores everything.
local function rig()
  local rec = { sent = {}, legends = {}, titles = {}, launched = 0, mismatch = 0, notices = {} }
  local saved = {
    launch = ui.launch,
    transport = rpc.transport,
    check = session_mod.check_chan,
    mismatch = session_mod.on_mismatch,
    grace = session_mod.CLOSE_GRACE,
    notify = vim.notify,
    choose = ui.choose,
  }
  ui.launch = function(opts)
    rec.launched = rec.launched + 1
    rec.opts = opts
    local f =
      float.open { rect = { row = 1, col = 1, width = 40, height = 10 }, title = " fake ", filetype = "opentui" }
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
      set_title = function(t)
        rec.titles[#rec.titles + 1] = t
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
  -- Run the real renderer choice on a machine without the binary too.
  ui.choose = function()
    return "opentui"
  end
  function rec.done()
    session_mod.reset()
    ui.launch, rpc.transport, session_mod.check_chan = saved.launch, saved.transport, saved.check
    session_mod.on_mismatch, session_mod.CLOSE_GRACE, vim.notify, ui.choose =
      saved.mismatch, saved.grace, saved.notify, saved.choose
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

--- Open the list and bring it to `ready`, the way the binary does.
local function open_ready(rec, s)
  local h = ui.list(s or spec())
  local id = rec.opts.env.OPENTUI_NVIM_SESSION
  eq({ ok = true }, rec.peer(id, "hello", { protocol = 1, binary_version = "0.1.0", kind = "list", chan = 5 }))
  eq({ ok = true }, rec.peer(id, "event", { action = "ready" }))
  return h, id
end

local function snapshot()
  return {
    wins = #vim.api.nvim_list_wins(),
    bufs = #vim.tbl_filter(function(b)
      return vim.api.nvim_buf_is_loaded(b)
    end, vim.api.nvim_list_bufs()),
    autocmds = #vim.api.nvim_get_autocmds {},
    sessions = session_mod.count(),
  }
end

describe("fake host", function()
  it("launches the host with the session id in its environment", function()
    local rec = rig()
    local h = ui.list(spec())
    eq(1, rec.launched)
    eq({ "host" }, rec.opts.args)
    ok(rec.opts.env.OPENTUI_NVIM_SESSION:find "^otn%-", rec.opts.env.OPENTUI_NVIM_SESSION)
    eq("Fake", rec.opts.title)
    ok(h:is_open())
    rec.done()
  end)

  it("hello is answered with a mount that has the stripped spec, the theme and the size", function()
    local rec = rig()
    ui.list(spec { on_select = function() end })
    local id = rec.opts.env.OPENTUI_NVIM_SESSION
    eq({ ok = true }, rec.peer(id, "hello", { protocol = 1, binary_version = "0.1.0", kind = "list", chan = 5 }))
    eq({ "mount" }, rec.sent_names())
    local m = rec.sent[1]
    eq(5, m.chan)
    eq(id, m.env.session)
    eq(1, m.env.v)
    local p = m.env.payload
    eq("list", p.spec.kind)
    eq(true, p.spec.has_on_select)
    eq(false, p.spec.has_on_action)
    eq({ width = 40, height = 10 }, p.size)
    ok(p.theme.tokens.fg and p.theme.tokens.key, "theme tokens")
    eq({ truecolor = p.theme.truecolor }, p.capabilities)
    -- the data stayed in Lua
    ok(not vim.json.encode(p):find "kept in lua", "row data went over the wire")
    -- and what Lua produced is valid against the schema
    eq({}, schema_lib.validate_message(schema, m.env))
    rec.done()
  end)

  it("a select event calls on_select with the row (data re-attached) and the context", function()
    local rec = rig()
    local got
    local h, id = open_ready(
      rec,
      spec {
        on_select = function(row, ctx)
          got = { row = row, ctx = ctx }
        end,
      }
    )
    rec.peer(id, "event", { action = "select", row = "r1", section = "a", marked = { "r2" }, query = "on" })
    eq("r1", got.row.id)
    eq({ payload = "kept in lua" }, got.row.data)
    eq({ id = "a", title = "A" }, got.ctx.section)
    eq({ "r2" }, got.ctx.marked)
    eq("on", got.ctx.query)
    eq(h, got.ctx.handle)
    rec.done()
  end)

  it("an action event calls on_action(action, ctx); marks events only update the marks", function()
    local rec = rig()
    local actions, selects = {}, 0
    local _, id = open_ready(
      rec,
      spec {
        on_select = function()
          selects = selects + 1
        end,
        on_action = function(action, ctx)
          actions[#actions + 1] = { action, ctx.row and ctx.row.id, ctx.marked }
        end,
      }
    )
    rec.peer(id, "event", { action = "marks", row = "r1", section = "a", marked = { "r1", "r2" }, query = "" })
    eq({}, actions)
    rec.peer(id, "event", { action = "tag", row = "r2", section = "a" })
    eq(
      { { "tag", "r2", { "r1", "r2" } } },
      actions,
      "the marks event was remembered; the tag event carried none so they stay"
    )
    eq(0, selects)
    rec.done()
  end)

  it("a callback that throws is a notice, and the window stays", function()
    local rec = rig()
    local h, id = open_ready(
      rec,
      spec {
        on_select = function()
          error "boom"
        end,
      }
    )
    eq({ ok = true }, rec.peer(id, "event", { action = "select", row = "r1", section = "a", marked = {}, query = "" }))
    vim.wait(500, function()
      return #rec.notices > 0
    end)
    ok(rec.notices[1].msg:find "on_select" and rec.notices[1].msg:find "boom", vim.inspect(rec.notices))
    eq(vim.log.levels.ERROR, rec.notices[1].level)
    ok(h:is_open())
    rec.done()
  end)

  it("the legend message sets the float footer, with the drop order", function()
    local rec = rig()
    local _, id = open_ready(rec)
    local items = { { key = "j/k", desc = "move", priority = 2 }, { key = "q", desc = "close", priority = 0 } }
    eq({ ok = true }, rec.peer(id, "legend", { items = items, drop = { "j/k" } }))
    eq({ { items = items, drop = { "j/k" } } }, rec.legends)
    rec.done()
  end)

  describe("patches", function()
    it("set_rows before the TUI is ready is queued and sent once, in order", function()
      local rec = rig()
      local h = ui.list(spec())
      local id = rec.opts.env.OPENTUI_NVIM_SESSION
      rec.peer(id, "hello", { protocol = 1, binary_version = "0.1.0", kind = "list", chan = 5 })
      h:set_rows("b", { { id = "n1", label = "new" } })
      h:set_title "Renamed"
      eq({ "mount" }, rec.sent_names(), "nothing yet")
      rec.peer(id, "event", { action = "ready" })
      eq({ "mount", "patch", "patch" }, rec.sent_names())
      eq({ { path = "sections.b.rows", value = { { id = "n1", label = "new" } } } }, rec.sent[2].env.payload.ops)
      eq({ { path = "title", value = "Renamed" } }, rec.sent[3].env.payload.ops)
      for _, s in ipairs(rec.sent) do
        eq({}, schema_lib.validate_message(schema, s.env))
      end
      eq({ "Renamed" }, rec.titles, "the float title follows")
      rec.done()
    end)

    it("after ready, patches go out at once; the data of new rows is reachable by later events", function()
      local rec = rig()
      local got
      local h, id = open_ready(
        rec,
        spec {
          on_select = function(row)
            got = row
          end,
        }
      )
      h:set_rows("b", { { id = "n1", label = "new", data = "fresh" } })
      eq("patch", rec.sent[#rec.sent].env.name)
      rec.peer(id, "event", { action = "select", row = "n1", section = "b", marked = {}, query = "" })
      eq("fresh", got.data)
      h:mark { "r1", "n1" }
      eq({ { path = "marks", value = { "r1", "n1" } } }, rec.last("patch").payload.ops)
      rec.done()
    end)

    it("update() validates before anything is sent", function()
      local rec = rig()
      local h = open_ready(rec)
      local n = #rec.sent
      local ok_, err = pcall(h.set_rows, h, "a", { { label = "no id" } })
      eq(false, ok_)
      ok(err:find("sections.a.rows[1].id", 1, true), err)
      eq(n, #rec.sent)
      rec.done()
    end)
  end)

  describe("refusals: dispatch never evaluates and only serves live sessions", function()
    it("an unknown message name is refused, whatever it carries", function()
      local rec = rig()
      local _, id = open_ready(rec)
      _G.opentui_pwned = nil
      local r = rec.peer(id, "evaluate", { code = "_G.opentui_pwned = true" })
      eq(false, r.ok)
      ok(r.error:find "unknown message", r.error)
      eq(nil, _G.opentui_pwned)
      for _, name in ipairs { "mount", "patch", "theme", "close", "__index", "dispatch", "handle" } do
        eq(false, rec.peer(id, name, {}).ok, name)
      end
      rec.done()
    end)

    it("an unknown or finished session is refused", function()
      local rec = rig()
      local h, id = open_ready(rec)
      eq(false, rec.peer("nope", "event", { action = "select" }).ok)
      h:close()
      rec.exit(0)
      eq(false, rec.peer(id, "event", { action = "select" }).ok)
      rec.done()
    end)

    it("a wrong version, missing session or non-table is refused without raising", function()
      local rec = rig()
      local _, id = open_ready(rec)
      eq(false, rpc.dispatch({ v = 2, session = id, name = "event", payload = {} }).ok)
      eq(false, rpc.dispatch({ v = 1, name = "event", payload = {} }).ok)
      eq(false, rpc.dispatch({ v = 1, session = id, name = "event", payload = "x" }).ok)
      eq(false, rpc.dispatch("event").ok)
      eq(false, rpc.dispatch(nil).ok)
      rec.done()
    end)

    it("a hello from a channel that is not the session's client is refused", function()
      local rec = rig()
      ui.list(spec())
      local id = rec.opts.env.OPENTUI_NVIM_SESSION
      local r = rec.peer(id, "hello", { protocol = 1, binary_version = "x", kind = "list", chan = 99 })
      eq(false, r.ok)
      ok(r.error:find "not this session's client", r.error)
      eq({}, rec.sent)
      rec.done()
    end)

    it("send refuses names that are not Lua-to-TUI", function()
      local ok_ = pcall(rpc.send, { chan = 1, id = "x" }, "event", {})
      eq(false, ok_)
    end)
  end)

  describe("protocol version", function()
    it(
      "a binary with another protocol closes the window with a notice naming both versions and asks for a rebuild",
      function()
        local rec = rig()
        local closed
        local h = ui.list(spec {
          on_close = function(reason)
            closed = reason
          end,
        })
        local id = rec.opts.env.OPENTUI_NVIM_SESSION
        eq({ ok = true }, rec.peer(id, "hello", { protocol = 7, binary_version = "9.9.9", kind = "list", chan = 5 }))
        vim.wait(1000, function()
          return closed ~= nil and rec.mismatch > 0
        end)
        eq("error", closed)
        eq(1, rec.mismatch)
        local text = table.concat(
          vim.tbl_map(function(n)
            return n.msg
          end, rec.notices),
          "\n"
        )
        ok(text:find "protocol 7" and text:find "speaks 1", text)
        eq({}, rec.sent, "no mount was sent")
        eq(false, h:is_open())
        rec.done()
      end
    )
  end)

  describe("close and teardown", function()
    it("h:close() asks the TUI to close; its closing message and exit run on_close once and clean up", function()
      local before = snapshot()
      local rec = rig()
      local reasons = {}
      local h, id = open_ready(
        rec,
        spec {
          on_close = function(r)
            reasons[#reasons + 1] = r
          end,
        }
      )
      ok(snapshot().wins > before.wins)
      h:close()
      eq({ "close" }, { rec.last "close" and "close" })
      eq("quit", rec.last("close").payload.reason)
      eq({}, schema_lib.validate_message(schema, rec.last "close"))
      rec.peer(id, "closing", { reason = "quit" })
      rec.exit(0)
      eq({ "quit" }, reasons)
      eq(false, h:is_open())
      rec.exit(0) -- a second exit event changes nothing
      eq({ "quit" }, reasons)
      rec.done()
      eq(before, snapshot(), "windows, buffers, autocmds and sessions are back to where they were")
    end)

    it("a TUI that quits by itself (q) reports reason quit", function()
      local before = snapshot()
      local rec = rig()
      local reasons = {}
      local h, id = open_ready(
        rec,
        spec {
          on_close = function(r)
            reasons[#reasons + 1] = r
          end,
        }
      )
      rec.peer(id, "closing", { reason = "quit" })
      rec.exit(0)
      eq({ "quit" }, reasons)
      eq(false, h:is_open())
      eq(nil, session_mod.get(id))
      rec.done()
      eq(before, snapshot())
    end)

    it("close(reason) passes the reason to the TUI and to on_close", function()
      local rec = rig()
      local reasons = {}
      local h, id = open_ready(
        rec,
        spec {
          on_close = function(r)
            reasons[#reasons + 1] = r
          end,
        }
      )
      h:close "select"
      eq("select", rec.last("close").payload.reason)
      rec.peer(id, "closing", { reason = "select" })
      rec.exit(0)
      eq({ "select" }, reasons)
      rec.done()
    end)

    it("a TUI that does not answer a close is stopped after the grace period and the session still ends", function()
      local before = snapshot()
      local rec = rig()
      local reasons = {}
      local h = open_ready(
        rec,
        spec {
          on_close = function(r)
            reasons[#reasons + 1] = r
          end,
        }
      )
      h:close()
      vim.wait(2000, function()
        return #reasons > 0
      end)
      eq({ "quit" }, reasons)
      eq(1, rec.stopped)
      eq(false, h:is_open())
      rec.done()
      eq(before, snapshot())
    end)

    it("a process that dies with a non-zero code is reason error, and its last output is shown", function()
      local rec = rig()
      local reasons = {}
      ui.list(spec {
        on_close = function(r)
          reasons[#reasons + 1] = r
        end,
      })
      rec.opts.on_exit(1, { "line one", "TypeError: boom" })
      eq({ "error" }, reasons)
      vim.wait(500, function()
        return #rec.notices > 0
      end)
      ok(rec.notices[1].msg:find "TypeError: boom", vim.inspect(rec.notices))
      rec.done()
    end)

    it("closing before the TUI said hello just stops the job", function()
      local before = snapshot()
      local rec = rig()
      local reasons = {}
      local h = ui.list(spec {
        on_close = function(r)
          reasons[#reasons + 1] = r
        end,
      })
      h:close()
      vim.wait(2000, function()
        return #reasons > 0
      end)
      eq({ "quit" }, reasons)
      eq(1, rec.stopped)
      rec.done()
      eq(before, snapshot())
    end)

    it("the theme subscription ends with the session", function()
      local theme = require "opentui.theme"
      local rec = rig()
      eq(0, theme.subscriber_count())
      local h = ui.list(spec())
      eq(1, theme.subscriber_count())
      h:close()
      vim.wait(2000, function()
        return not h:is_open()
      end)
      eq(0, theme.subscriber_count())
      rec.done()
    end)
  end)

  describe("theme changes", function()
    it("a ColorScheme event re-sends the tokens to an open window, and stops after teardown", function()
      local rec = rig()
      local h, id = open_ready(rec)
      local n = #rec.sent
      vim.api.nvim_exec_autocmds("ColorScheme", {})
      eq("theme", rec.sent[n + 1].env.name)
      eq({}, schema_lib.validate_message(schema, rec.sent[n + 1].env))
      vim.api.nvim_exec_autocmds("User", { pattern = "Base46Reload" })
      eq(n + 2, #rec.sent)
      h:close()
      rec.peer(id, "closing", { reason = "quit" })
      rec.exit(0)
      local after = #rec.sent
      vim.api.nvim_exec_autocmds("ColorScheme", {})
      eq(after, #rec.sent, "nothing is sent to a closed window")
      rec.done()
    end)
  end)

  describe("one window per id", function()
    it("opening the same spec again refocuses and returns the same handle", function()
      local rec = rig()
      local h1 = ui.list(spec())
      local h2 = ui.list(spec())
      eq(h1, h2)
      eq(1, rec.launched)
      rec.done()
    end)

    it("a different spec with the same id replaces the old window; the old one closes with `replaced`", function()
      local rec = rig()
      local reasons = {}
      local h1 = ui.list(spec {
        on_close = function(r)
          reasons[#reasons + 1] = r
        end,
      })
      local first_exit = rec.exit
      local h2 = ui.list(spec { title = "Other" })
      eq(2, rec.launched)
      ok(h1 ~= h2)
      vim.wait(2000, function()
        return #reasons > 0
      end)
      eq({ "replaced" }, reasons)
      eq(false, h1:is_open())
      ok(h2:is_open())
      eq(h2, ui.open_lists["fake.list"])
      first_exit(0)
      rec.done()
    end)
  end)
end)
