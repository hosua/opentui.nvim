--- Headless Neovim plus the real binary: a window opened with `parent = handle` is drawn inside the
--- parent's process (one terminal job for both), takes the keys while it is open, gives them back when
--- it closes, and ends with its parent. Needs the built binary (`make build`).
local ui = require "opentui.ui"
local session_mod = require "opentui.session"
local opentui = require "opentui"

if vim.fn.executable(opentui.bin()) == 0 then
  error("build the binary first: make build", 0)
end
require("opentui.config").resolve { auto_build = false }
vim.o.columns, vim.o.lines = 120, 40

local function term_text(h)
  return table.concat(vim.api.nvim_buf_get_lines(h.session.term.float.buf, 0, -1, false), "\n")
end

local function send(h, keys)
  vim.api.nvim_chan_send(vim.bo[h.session.term.float.buf].channel, keys)
end

local function wait(what, cond, ms)
  if not vim.wait(ms or 15000, cond, 20) then
    error("timed out waiting for " .. what, 2)
  end
end

local function screen(h, text)
  wait("`" .. text .. "` on screen", function()
    return term_text(h):find(text, 1, true)
  end)
end

local function gone(h, text)
  wait("`" .. text .. "` to leave the screen", function()
    return not term_text(h):find(text, 1, true)
  end)
end

--- Terminal jobs alive: one per process-backed window.
local function jobs()
  local n = 0
  for _, c in ipairs(vim.api.nvim_list_chans()) do
    if c.mode == "terminal" then
      n = n + 1
    end
  end
  return n
end

local function rows(prefix)
  return {
    {
      id = "s",
      title = "S",
      rows = {
        { id = prefix .. "1", label = prefix .. " first" },
        { id = prefix .. "2", label = prefix .. " second" },
      },
    },
  }
end

local function ready(h)
  wait("the host to say ready", function()
    return h.session and h.session.ready
  end)
end

describe("a stacked window with the real binary", function()
  it("shares the parent's process, owns the keys while open, and ends with the parent", function()
    local picked = {}
    local closed = {}
    local function mk(id, prefix, extra)
      return vim.tbl_extend("force", {
        id = id,
        title = prefix:upper(),
        sections = rows(prefix),
        on_select = function(row)
          picked[#picked + 1] = row.id
        end,
        on_close = function(reason)
          closed[#closed + 1] = id .. ":" .. reason
        end,
      }, extra or {})
    end
    local ok_, err = pcall(function()
      local parent = ui.list(mk("it.parent", "alpha"))
      ready(parent)
      eq(1, jobs())
      local job = parent.session.term.job

      -- open: no second job, drawn in the parent's terminal
      local child = ui.list(mk("it.child", "bravo", { parent = parent }))
      ready(child)
      eq(1, jobs(), "no second process")
      eq(2, session_mod.count())
      screen(parent, "BRAVO")
      screen(parent, "bravo first")

      -- keys: the child answers while it is open, the parent does not
      send(parent, "jj\r")
      wait("the child's select", function()
        return #picked == 1
      end)
      eq({ "bravo2" }, picked)

      -- close from Lua: the overlay leaves, the parent is still there and has the keys again
      child:close "select"
      wait("the child to end", function()
        return not child:is_open()
      end)
      gone(parent, "BRAVO")
      eq({ "it.child:select" }, closed)
      ok(parent:is_open())
      send(parent, "jj\r")
      wait("the parent's select", function()
        return #picked == 2
      end)
      eq("alpha2", picked[2])

      -- the user closes it with q: same, and the parent stays
      local again = ui.list(mk("it.child", "charlie", { parent = parent }))
      ready(again)
      screen(parent, "CHARLIE")
      send(parent, "q")
      wait("the user's close", function()
        return not again:is_open()
      end)
      gone(parent, "CHARLIE")
      eq("it.child:quit", closed[2])
      ok(parent:is_open())

      -- closing the parent closes a child that is open
      local last = ui.list(mk("it.child", "delta", { parent = parent }))
      ready(last)
      screen(parent, "DELTA")
      parent:close()
      wait("both to end", function()
        return session_mod.count() == 0
      end)
      ok(not last:is_open())
      eq("it.child:parent", closed[3])
      ok(vim.fn.jobwait({ job }, 5000)[1] ~= -1, "the process is still running")
      eq(0, jobs())
    end)
    for _, w in pairs(ui.open_lists) do
      pcall(w.close, w)
    end
    vim.wait(2000, function()
      return session_mod.count() == 0
    end, 10)
    session_mod.reset()
    ui.open_lists = {}
    if not ok_ then
      error(err, 0)
    end
  end)
end)
