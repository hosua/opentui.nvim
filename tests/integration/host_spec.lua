--- Headless Neovim plus the real binary: `ui.list` opens the host in a float, the binary connects
--- to this Neovim's $NVIM socket, and keys sent to the terminal come back as callbacks. Needs
--- the built binary (`make build`). Every process the test starts is stopped in `finish`.
local ui = require "opentui.ui"
local session_mod = require "opentui.session"
local opentui = require "opentui"
local root = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h:h:h")

if vim.fn.executable(opentui.bin()) == 0 then
  error("build the binary first: make build", 0)
end
require("opentui.config").resolve { auto_build = false }
vim.o.columns, vim.o.lines = 120, 40

local function spec(extra)
  return vim.tbl_extend("force", {
    id = "it.list",
    title = "Integration list",
    multi = true,
    search = true,
    intro = { "Declared in Lua." },
    sections = {
      {
        id = "targets",
        title = "Targets",
        rows = {
          { id = "wt", label = "working tree", hint = "3 files changed", data = { secret = "wt" } },
          { id = "trunk", label = "origin/main", hint = "2 ahead", hl = "warn" },
        },
      },
      { id = "danger", title = "Meaning", rows = { { id = "d1", label = "danger row", hl = "danger" } } },
    },
    keys = { { key = "t", desc = "tag", action = "tag" } },
  }, extra or {})
end

local function term_text(h)
  local buf = h.session.term.float.buf
  return table.concat(vim.api.nvim_buf_get_lines(buf, 0, -1, false), "\n")
end

local function send(h, keys)
  local chan = vim.bo[h.session.term.float.buf].channel
  vim.api.nvim_chan_send(chan, keys)
end

local function wait(what, cond, ms)
  local done = vim.wait(ms or 15000, cond, 20)
  if not done then
    error("timed out waiting for " .. what, 2)
  end
end

local jobs = {}

--- Ask every open window to close (the host exits by itself, as it does for a user), and only then
--- stop what is left. Stopping a host in the middle of a frame can leave Neovim's terminal channel
--- spinning in its event loop (seen with the table/tree/tabs host), so a test ends a window the way
--- a user does.
local function close_politely()
  for _, w in pairs(ui.open_lists) do
    if w:is_open() then
      pcall(w.close, w)
    end
  end
  vim.wait(2000, function()
    return session_mod.count() == 0
  end, 10)
end

--- Open the list, run `fn(h)`, and always stop what was started.
local function with_window(s, fn)
  local h = ui.list(s)
  local session = h.session
  local job = session and session.term and session.term.job
  if job then
    jobs[#jobs + 1] = job
  end
  local ok, err = pcall(fn, h)
  close_politely()
  session_mod.reset()
  for _, j in ipairs(jobs) do
    pcall(vim.fn.jobstop, j)
  end
  jobs = {}
  ui.open_lists = {}
  if not ok then
    error(err, 0)
  end
end

local function ready(h)
  wait("the host to say ready", function()
    return h.session and h.session.ready
  end)
end

describe("host with the real binary", function()
  it("opens, draws the spec in the terminal buffer, and keys come back as callbacks", function()
    local selected, actions, closed = {}, {}, nil
    local wins = #vim.api.nvim_list_wins()
    with_window(
      spec {
        on_select = function(row, ctx)
          selected[#selected + 1] = { row.id, row.data and row.data.secret, ctx.section.id, vim.deepcopy(ctx.marked) }
        end,
        on_action = function(action, ctx)
          actions[#actions + 1] = { action, ctx.row and ctx.row.id }
        end,
        on_close = function(reason)
          closed = reason
        end,
      },
      function(h)
        ok(h.session, "the opentui renderer was chosen")
        ready(h)
        -- the terminal buffer shows the section titles and rows
        wait("the first frame", function()
          local t = term_text(h)
          return t:find("Targets", 1, true) and t:find("working tree", 1, true)
        end)
        local t = term_text(h)
        ok(t:find("How to read this window", 1, true), t)
        ok(t:find("origin/main", 1, true), t)
        ok(t:find("danger row", 1, true), t)
        -- the float's border is Neovim's: title in the top border, the legend fed over RPC in the footer
        local cfg = vim.api.nvim_win_get_config(h.session.term.float.win)
        ok(vim.inspect(cfg.title):find("Integration list", 1, true), vim.inspect(cfg.title))
        wait("the legend over rpc", function()
          local f = vim.api.nvim_win_get_config(h.session.term.float.win).footer
          return f and vim.inspect(f):find("close", 1, true)
        end)
        local footer = vim.inspect(vim.api.nvim_win_get_config(h.session.term.float.win).footer)
        for _, want in ipairs { "j/k", "move", "tag", "close" } do
          ok(footer:find(want, 1, true), ("footer lacks %q: %s"):format(want, footer))
        end
        -- cursor starts on the intro header; move to the first row and select it
        send(h, "jj") -- intro, targets, wt
        send(h, "\r")
        wait("on_select", function()
          return #selected > 0
        end)
        eq({ "wt", "wt", "targets", {} }, selected[1])
        -- a plugin key
        send(h, "t")
        wait("on_action", function()
          return #actions > 0
        end)
        eq({ "tag", "wt" }, actions[1])
        -- marks: space marks the row, and the next select reports it
        send(h, " ")
        send(h, "\r")
        wait("a select with marks", function()
          return #selected > 1
        end)
        eq({ "wt" }, selected[2][4])
        wait("the mark on screen", function()
          return term_text(h):find("●", 1, true)
        end)
        -- a patch from Lua changes what is drawn, the cursor id survives
        h:set_rows("targets", { { id = "new1", label = "brand new row" }, { id = "wt", label = "working tree" } })
        wait("the patched rows", function()
          return term_text(h):find("brand new row", 1, true)
        end)
        send(h, "\r")
        wait("select after patch", function()
          return #selected > 2
        end)
        eq("wt", selected[3][1], "the cursor stayed on its row id")
        -- q closes
        send(h, "q")
        wait("on_close", function()
          return closed ~= nil
        end)
        eq("quit", closed)
        wait("the session to end", function()
          return session_mod.count() == 0
        end)
        eq(false, h:is_open())
      end
    )
    eq(wins, #vim.api.nvim_list_wins())
  end)

  it("h:close() ends the host process and the session", function()
    local closed
    with_window(
      spec {
        on_close = function(r)
          closed = r
        end,
      },
      function(h)
        ready(h)
        local job = h.session.term.job
        h:close()
        wait("on_close", function()
          return closed ~= nil
        end)
        eq("quit", closed)
        local code = vim.fn.jobwait({ job }, 5000)[1]
        ok(code ~= -1, "the process is still running") -- exit code, or -3 once the job is gone
      end
    )
  end)

  it("a patch sent before the first frame is applied once it is up", function()
    with_window(spec(), function(h)
      h:set_rows("danger", { { id = "early", label = "sent early" } })
      ready(h)
      wait("the early patch", function()
        return term_text(h):find("sent early", 1, true)
      end)
    end)
  end)

  it("the theme message reaches the host: a ColorScheme event re-sends tokens, drawing continues", function()
    with_window(spec(), function(h)
      ready(h)
      vim.api.nvim_exec_autocmds("ColorScheme", {})
      send(h, "jj")
      wait("a frame after the theme change", function()
        return term_text(h):find("Targets", 1, true)
      end)
    end)
  end)

  it("measures: time from open() to the first frame, and a key press to its callback (median of 10)", function()
    local first, seen, key = {}, {}, {}
    for _ = 1, 10 do
      local fired
      local t0 = vim.uv.hrtime()
      with_window(
        spec {
          on_action = function()
            fired = vim.uv.hrtime()
          end,
        },
        function(h)
          ready(h)
          first[#first + 1] = (h.session.ready_at - t0) / 1e6
          -- the first frame as the terminal buffer shows it
          wait("the first frame", function()
            return term_text(h):find("Targets", 1, true)
          end)
          seen[#seen + 1] = (vim.uv.hrtime() - t0) / 1e6
          local t1 = vim.uv.hrtime()
          send(h, "jjjt")
          wait("on_action", function()
            return fired ~= nil
          end)
          key[#key + 1] = (fired - t1) / 1e6
        end
      )
    end
    table.sort(first)
    table.sort(seen)
    table.sort(key)
    local function median(t)
      return (t[5] + t[6]) / 2
    end
    io.stdout:write(
      ("MEASURE open_to_host_ready_ms median=%.0f min=%.0f max=%.0f\n"):format(median(first), first[1], first[10])
    )
    io.stdout:write(
      ("MEASURE open_to_first_frame_in_buffer_ms median=%.0f min=%.0f max=%.0f\n"):format(
        median(seen),
        seen[1],
        seen[10]
      )
    )
    io.stdout:write(
      ("MEASURE keypress_to_callback_ms median=%.0f min=%.0f max=%.0f\n"):format(median(key), key[1], key[10])
    )
    ok(median(first) < 5000, "the first frame took " .. median(first) .. " ms")
  end)
end)
