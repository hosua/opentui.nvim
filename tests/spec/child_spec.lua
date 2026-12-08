--- A window stacked on another one (`parent = handle | true`) is an overlay in the parent's process: its
--- own session on the parent's connection, no float and no job. A scripted peer plays the binary through
--- the real `opentui.rpc.dispatch`; nothing is started. Covers opening, the keyboard staying with the
--- parent's window, closing the child (by Lua and by the user), closing the parent, the forced stop and
--- every case where the window opens on its own as before.
local ui = require "opentui.ui"
local session_mod = require "opentui.session"
local rig = require("fake_host").rig

local HELLO = { protocol = 1, binary_version = "0.1.0", kind = "host", chan = 5 }

local function parent_spec(extra)
  return vim.tbl_extend("force", {
    id = "child.parent",
    title = "Parent",
    sections = { { id = "a", title = "A", rows = { { id = "r1", label = "one" }, { id = "r2", label = "two" } } } },
  }, extra or {})
end

local function child_spec(extra)
  return vim.tbl_extend("force", {
    id = "child.palette",
    title = "Palette",
    sections = { { id = "p", title = "P", rows = { { id = "c1", label = "first" }, { id = "c2", label = "second" } } } },
  }, extra or {})
end

--- The parent, mounted and ready as the binary that can stack windows leaves it.
local function open_parent(rec, features)
  local h = ui.list(parent_spec())
  local id = rec.opts.env.OPENTUI_NVIM_SESSION
  eq({ ok = true }, rec.peer(id, "hello", vim.tbl_extend("force", HELLO, { features = features or { "child" } })))
  eq({ ok = true }, rec.peer(id, "event", { action = "ready" }))
  return h, id
end

--- The child's session id, from the `child_open` the parent was sent.
local function child_id(rec)
  local m = rec.last "child_open"
  return m and m.payload.child, m
end

local function floats()
  return #vim.tbl_filter(function(w)
    return vim.api.nvim_win_get_config(w).relative ~= ""
  end, vim.api.nvim_list_wins())
end

describe("stacked window", function()
  it("is drawn by the parent's process: child_open instead of a float and a job", function()
    local rec = rig()
    local parent, pid = open_parent(rec)
    local before = floats()
    local h = ui.list(child_spec { parent = parent })
    eq(1, rec.launched, "no second process")
    eq(before, floats(), "no second float")
    eq(2, session_mod.count())
    local cid, m = child_id(rec)
    ok(cid and cid ~= pid, "its own session id")
    eq(pid, m.session, "child_open travels on the parent's session")
    for _, sent in ipairs(rec.sent) do
      if sent.env.name == "child_open" then
        eq(5, sent.chan, "on the parent's channel")
      end
    end
    -- the fake float is 40x10: the child gets what fits inside it, border excluded
    ok(m.payload.width <= 38 and m.payload.height <= 8, vim.inspect(m.payload))
    ok(h:is_open())
    rec.done()
  end)

  it("says hello on the parent's connection and gets its mount there", function()
    local rec = rig()
    local parent = open_parent(rec)
    ui.list(child_spec { parent = parent })
    local cid = child_id(rec)
    eq({ ok = true }, rec.peer(cid, "hello", HELLO))
    local m = rec.last "mount"
    eq(cid, m.session)
    eq("list", m.payload.spec.kind)
    eq("child.palette", m.payload.spec.id)
    ok(m.payload.size.width <= 38 and m.payload.size.height <= 8, vim.inspect(m.payload.size))
    rec.done()
  end)

  it("refuses a hello from another connection", function()
    local rec = rig()
    local parent = open_parent(rec)
    ui.list(child_spec { parent = parent })
    local cid = child_id(rec)
    local res = rec.peer(cid, "hello", vim.tbl_extend("force", HELLO, { chan = 9 }))
    eq(false, res.ok)
    ok(res.error:find "parent", res.error)
    rec.done()
  end)

  it("runs the plugin's callbacks like any window", function()
    local rec = rig()
    local parent = open_parent(rec)
    local got
    ui.list(child_spec {
      parent = parent,
      on_select = function(row)
        got = row.id
      end,
    })
    local cid = child_id(rec)
    rec.peer(cid, "hello", HELLO)
    rec.peer(cid, "event", { action = "ready" })
    rec.peer(cid, "event", { action = "select", row = "c2", section = "p" })
    eq("c2", got)
    rec.done()
  end)

  it("a patch reaches the child's session, not the parent's", function()
    local rec = rig()
    local parent, pid = open_parent(rec)
    local child = ui.list(child_spec { parent = parent })
    local cid = child_id(rec)
    rec.peer(cid, "hello", HELLO)
    rec.peer(cid, "event", { action = "ready" })
    child:set_rows("p", { { id = "z", label = "zed" } })
    local p = rec.last "patch"
    eq(cid, p.session)
    ok(p.session ~= pid)
    rec.done()
  end)

  it("closing it from Lua sends close to it, and it ends when the process says so", function()
    local rec = rig()
    local parent = open_parent(rec)
    local closed
    local child = ui.list(child_spec {
      parent = parent,
      on_close = function(reason)
        closed = reason
      end,
    })
    local cid = child_id(rec)
    rec.peer(cid, "hello", HELLO)
    rec.peer(cid, "event", { action = "ready" })
    child:close "select"
    local m = rec.last "close"
    eq(cid, m.session)
    eq("select", m.payload.reason)
    eq(nil, closed, "not before the overlay ended")
    rec.peer(cid, "closing", { reason = "select" })
    eq({ ok = true }, rec.peer(cid, "child_closed", { reason = "select" }))
    eq("select", closed)
    eq(1, session_mod.count(), "the parent stays")
    ok(parent:is_open())
    ok(not child:is_open())
    rec.done()
  end)

  it("ends when the user closes it: the parent stays open", function()
    local rec = rig()
    local parent = open_parent(rec)
    local closed
    local child = ui.list(child_spec {
      parent = parent,
      on_close = function(reason)
        closed = reason
      end,
    })
    local cid = child_id(rec)
    rec.peer(cid, "hello", HELLO)
    rec.peer(cid, "event", { action = "ready" })
    rec.peer(cid, "closing", { reason = "quit" })
    rec.peer(cid, "child_closed", { reason = "quit" })
    eq("quit", closed)
    ok(not child:is_open())
    ok(parent:is_open())
    eq(1, session_mod.count())
    rec.done()
  end)

  it("is dropped by force when the overlay never answers close", function()
    local rec = rig()
    local parent = open_parent(rec)
    local child = ui.list(child_spec { parent = parent })
    local cid = child_id(rec)
    rec.peer(cid, "hello", HELLO)
    rec.peer(cid, "event", { action = "ready" })
    child:close()
    ok(vim.wait(500, function()
      return not child:is_open()
    end, 5))
    local drop = rec.last "child_drop"
    ok(drop, "child_drop sent")
    eq(cid, drop.payload.child)
    eq(1, session_mod.count())
    rec.done()
  end)

  it("a window that never mounted is dropped at once", function()
    local rec = rig()
    local parent = open_parent(rec)
    local child = ui.list(child_spec { parent = parent })
    child:close()
    ok(vim.wait(500, function()
      return not child:is_open()
    end, 5))
    ok(rec.last "child_drop")
    rec.done()
  end)

  it('closing the parent closes the child, which hears "parent"', function()
    local rec = rig()
    local parent = open_parent(rec)
    local closed
    local child = ui.list(child_spec {
      parent = parent,
      on_close = function(reason)
        closed = reason
      end,
    })
    local cid = child_id(rec)
    rec.peer(cid, "hello", HELLO)
    rec.peer(cid, "event", { action = "ready" })
    parent:close()
    eq("parent", closed, "at once, not after the grace")
    ok(not child:is_open())
    eq(nil, session_mod.get(cid))
    -- the parent's process goes with its overlay: nothing is sent to drop it
    eq(nil, rec.last "child_drop")
    rec.done()
  end)

  it("a confirm over a window answers through the same overlay path", function()
    local rec = rig()
    local parent = open_parent(rec)
    local choice = "unset"
    ui.confirm {
      parent = parent,
      title = "Kill?",
      lines = { "really" },
      choices = { { key = "y", label = "yes" }, { key = "n", label = "no", default = true } },
      on_choice = function(key)
        choice = key
      end,
    }
    eq(1, rec.launched)
    local cid = child_id(rec)
    rec.peer(cid, "hello", HELLO)
    eq("confirm", rec.last("mount").payload.spec.kind)
    rec.peer(cid, "event", { action = "ready" })
    rec.peer(cid, "event", { action = "choice", value = "n" })
    eq("n", choice)
    rec.done()
  end)

  it("a child's handle as parent stacks on the same window", function()
    local rec = rig()
    local parent, pid = open_parent(rec)
    local first = ui.list(child_spec { parent = parent })
    local second = ui.list(child_spec { id = "child.second", parent = first })
    eq(1, rec.launched)
    local m = rec.last "child_open"
    eq(pid, m.session, "hosted by the root, not by the first child")
    ok(second:is_open())
    eq(3, session_mod.count())
    rec.done()
  end)

  it("parent = true is the window that has the cursor", function()
    local rec = rig()
    local parent = open_parent(rec)
    vim.api.nvim_set_current_win(rec.float.win)
    ui.list(child_spec { parent = true })
    eq(1, rec.launched)
    ok(rec.last "child_open")
    rec.done()
    ok(parent)
  end)

  describe("opens as a window of its own", function()
    it("when the binary cannot stack windows", function()
      local rec = rig()
      local parent = open_parent(rec, {})
      ui.list(child_spec { parent = parent })
      eq(2, rec.launched)
      eq(nil, rec.last "child_open")
      rec.done()
    end)

    it("when the parent has not mounted yet", function()
      local rec = rig()
      local parent = ui.list(parent_spec())
      ui.list(child_spec { parent = parent })
      eq(2, rec.launched)
      rec.done()
    end)

    it("when the parent is closing", function()
      local rec = rig()
      local parent = open_parent(rec)
      parent:close()
      ui.list(child_spec { parent = parent })
      eq(2, rec.launched)
      rec.done()
    end)

    it("when parent = true and the cursor is not in a window of ours", function()
      local rec = rig()
      open_parent(rec)
      vim.cmd "wincmd p"
      vim.api.nvim_set_current_win(vim.api.nvim_list_wins()[1])
      ui.list(child_spec { parent = true })
      eq(2, rec.launched)
      rec.done()
    end)

    it("when it is not modal", function()
      local rec = rig()
      local parent = open_parent(rec)
      ui.list(child_spec { parent = parent, modal = false })
      eq(2, rec.launched)
      rec.done()
    end)

    it("when the parent is false or absent", function()
      local rec = rig()
      open_parent(rec)
      ui.list(child_spec { parent = false })
      eq(2, rec.launched)
      rec.done()
    end)
  end)

  it("child_closed from a window that is not stacked is refused", function()
    local rec = rig()
    local _, pid = open_parent(rec)
    local res = rec.peer(pid, "child_closed", { reason = "quit" })
    eq(false, res.ok)
    ok(session_mod.get(pid), "the window stays")
    rec.done()
  end)

  it("raises on a parent that is neither a handle nor a boolean", function()
    local rec = rig()
    local ok_, err = pcall(ui.list, child_spec { parent = "main" })
    eq(false, ok_)
    ok(tostring(err):find "parent", tostring(err))
    rec.done()
  end)

  it("leaves nothing behind", function()
    local rec = rig()
    local before = require("fake_host").snapshot()
    local parent = open_parent(rec)
    local child = ui.list(child_spec { parent = parent })
    local cid = child_id(rec)
    rec.peer(cid, "hello", HELLO)
    rec.peer(cid, "event", { action = "ready" })
    child:close()
    rec.peer(cid, "child_closed", { reason = "quit" })
    parent:close()
    ok(vim.wait(500, function()
      return session_mod.count() == 0
    end, 5))
    local after = require("fake_host").snapshot()
    eq(before.sessions, after.sessions)
    eq(before.autocmds, after.autocmds)
    rec.done()
  end)
end)
