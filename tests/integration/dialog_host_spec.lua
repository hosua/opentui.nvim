--- Headless Neovim plus the real binary for confirm, input and form: keys sent to the terminal
--- come back as callbacks, Lua's answers (validation, completions) show on screen, and every
--- window ends its process. Needs the built binary (`make build`).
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

local function footer(h)
  return vim.inspect(vim.api.nvim_win_get_config(h.session.term.float.win).footer)
end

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

--- Open with `open(spec)`, run `fn(h)`, and always stop what was started.
local function with_window(open, spec, fn)
  local h = open(spec)
  local job = h.session and h.session.term and h.session.term.job
  local ok, err = pcall(function()
    if not h.session then
      error "the opentui renderer was not chosen"
    end
    wait("the host to say ready", function()
      return h.session.ready
    end)
    fn(h)
  end)
  close_politely()
  session_mod.reset()
  if job then
    pcall(vim.fn.jobstop, job)
  end
  ui.open_lists = {}
  if not ok then
    error(err, 0)
  end
  return job
end

local function ended(h, job)
  wait("the session to end", function()
    return session_mod.count() == 0
  end)
  eq(false, h:is_open())
  if job then
    ok(vim.fn.jobwait({ job }, 5000)[1] ~= -1, "the process is still running")
  end
end

describe("confirm with the real binary", function()
  local function spec(extra)
    return vim.tbl_extend("force", {
      id = "it.confirm",
      title = "Discard changes",
      danger = true,
      lines = { "lua/mappings.lua", "This cannot be undone." },
      choices = { { key = "y", label = "discard" }, { key = "n", label = "keep", default = true } },
    }, extra or {})
  end

  it("draws the lines and choices, a choice key answers once, and the process ends", function()
    local got, closed = {}, nil
    local wins = #vim.api.nvim_list_wins()
    local h
    local job = with_window(
      function(s)
        h = ui.confirm(s)
        return h
      end,
      spec {
        on_choice = function(k)
          got[#got + 1] = k
        end,
        on_close = function(r)
          closed = r
        end,
      },
      function(hh)
        screen(hh, "This cannot be undone.")
        screen(hh, "discard")
        screen(hh, "keep")
        wait("the legend", function()
          return footer(hh):find("cancel", 1, true)
        end)
        for _, want in ipairs { "discard", "keep", "cancel" } do
          ok(footer(hh):find(want, 1, true), ("footer lacks %q: %s"):format(want, footer(hh)))
        end
        ok(vim.inspect(vim.api.nvim_win_get_config(hh.session.term.float.win).title):find("Discard changes", 1, true))
        ok(
          vim.wo[hh.session.term.float.win].winhighlight:find("FloatTitle:OpenTUITitleDanger", 1, true),
          "danger title (PopupError, guarded as OpenTUITitleDanger): " .. vim.wo[hh.session.term.float.win].winhighlight
        )
        send(hh, "y")
        wait("on_close", function()
          return closed ~= nil
        end)
      end
    )
    eq({ "y" }, got)
    eq("select", closed)
    ended(h, job)
    eq(wins, #vim.api.nvim_list_wins())
  end)

  it("⏎ answers the default; Esc is on_choice(nil)", function()
    local got = {}
    local closed
    local h
    local job = with_window(
      function(s)
        h = ui.confirm(s)
        return h
      end,
      spec {
        on_choice = function(k)
          got[#got + 1] = { k }
        end,
        on_close = function(r)
          closed = r
        end,
      },
      function(hh)
        screen(hh, "keep")
        send(hh, "\r")
        wait("on_close", function()
          return closed ~= nil
        end)
      end
    )
    eq({ { "n" } }, got)
    ended(h, job)

    got, closed = {}, nil
    job = with_window(
      function(s)
        h = ui.confirm(s)
        return h
      end,
      spec {
        on_choice = function(k)
          got[#got + 1] = { k }
        end,
        on_close = function(r)
          closed = r
        end,
      },
      function(hh)
        screen(hh, "keep")
        send(hh, "\27")
        wait("on_close", function()
          return closed ~= nil
        end)
      end
    )
    eq({ { nil } }, got)
    eq("quit", closed)
    ended(h, job)
  end)

  it("confirm.sync returns the key typed into the real window", function()
    local result
    local saved_ui = ui.has_ui
    -- headless has no UI, where confirm.sync answers the default at once; this test types the key
    ui.has_ui = function()
      return true
    end
    vim.defer_fn(function()
      local h = ui.open_lists["it.confirm.sync"]
      if h and h.session then
        wait("ready", function()
          return h.session.ready
        end)
        send(h, "n")
      end
    end, 20)
    -- confirm.sync waits for ever by design; if the key never arrives the window is closed, so the
    -- spec fails (result nil) instead of hanging the run.
    vim.defer_fn(function()
      local h = ui.open_lists["it.confirm.sync"]
      if h and h:is_open() then
        h:close()
      end
    end, 20000)
    local ok_, err = pcall(function()
      result = ui.confirm.sync(spec { id = "it.confirm.sync" })
    end)
    ui.has_ui = saved_ui
    session_mod.reset()
    ui.open_lists = {}
    if not ok_ then
      error(err, 0)
    end
    eq("n", result)
  end)
end)

describe("input with the real binary", function()
  local function spec(extra)
    return vim.tbl_extend("force", {
      id = "it.input",
      title = "New branch",
      prompt = "Branch name",
      default = "feature/",
      validate = function(t)
        if t:find " " then
          return "no spaces allowed"
        end
      end,
      complete = function(t)
        return vim.tbl_filter(function(b)
          return vim.startswith(b, t)
        end, { "feature/alpha", "feature/beta", "main" })
      end,
    }, extra or {})
  end

  it("shows the default; validation puts an error on screen and blocks the submit; a fix submits", function()
    local got = {}
    local h
    local job = with_window(
      function(s)
        h = ui.input(s)
        return h
      end,
      spec {
        on_submit = function(t)
          got[#got + 1] = t
        end,
      },
      function(hh)
        screen(hh, "Branch name")
        screen(hh, "feature/")
        send(hh, "a b")
        screen(hh, "no spaces allowed")
        send(hh, "\r")
        -- blocked: nothing submitted, window still open
        vim.wait(300, function()
          return #got > 0
        end, 20)
        eq({}, got)
        ok(hh:is_open())
        send(hh, "\127\127\127") -- backspace x3: "feature/"
        wait("the error to clear", function()
          return not term_text(hh):find("no spaces allowed", 1, true)
        end)
        send(hh, "x\r")
        wait("on_submit", function()
          return #got > 0
        end)
      end
    )
    eq({ "feature/x" }, got)
    ended(h, job)
  end)

  it("Tab asks Lua for candidates and cycles through them", function()
    local got
    local h
    local job = with_window(
      function(s)
        h = ui.input(s)
        return h
      end,
      spec {
        on_submit = function(t)
          got = t
        end,
      },
      function(hh)
        screen(hh, "feature/")
        send(hh, "\t")
        screen(hh, "⇥ 1/2")
        send(hh, "\t")
        screen(hh, "⇥ 2/2")
        screen(hh, "feature/beta")
        send(hh, "\r")
        wait("on_submit", function()
          return got ~= nil
        end)
      end
    )
    eq("feature/beta", got)
    ended(h, job)
  end)

  it("a secret is masked on screen and submitted as typed; Esc is on_submit(nil)", function()
    local got
    local h
    local job = with_window(
      function(s)
        h = ui.input(s)
        return h
      end,
      (function()
        local s = spec {
          id = "it.secret",
          secret = true,
          default = "",
          on_submit = function(t)
            got = { t }
          end,
        }
        s.complete = nil -- a secret is never completed
        return s
      end)(),
      function(hh)
        send(hh, "hunter2")
        screen(hh, "•••••••")
        ok(not term_text(hh):find("hunter2", 1, true), "the secret is on screen")
        send(hh, "\r")
        wait("on_submit", function()
          return got ~= nil
        end)
      end
    )
    eq({ "hunter2" }, got)
    ended(h, job)
  end)

  it("Esc is on_submit(nil)", function()
    local got
    local h
    local job = with_window(
      function(s)
        h = ui.input(s)
        return h
      end,
      spec {
        on_submit = function(t)
          got = { t }
        end,
      },
      function(hh)
        screen(hh, "feature/")
        send(hh, "\27")
        wait("on_submit", function()
          return got ~= nil
        end)
      end
    )
    eq({ nil }, got)
    ended(h, job)
  end)
end)

describe("form with the real binary", function()
  local function spec(extra)
    return vim.tbl_extend("force", {
      id = "it.form",
      title = "Settings",
      fields = {
        { id = "name", label = "Name", type = "text", value = "opentui" },
        { id = "auto", label = "Autosave", type = "toggle", value = true },
        { id = "mode", label = "Mode", type = "choice", choices = { "fast", "safe", "paranoid" }, value = "safe" },
        { id = "retries", label = "Retries", type = "number", value = 3, min = 0, max = 10 },
      },
    }, extra or {})
  end

  it("toggles, cycles, edits text and numbers, reports changes, and submits the values with ^S", function()
    local changes, got = {}, nil
    local h
    local job = with_window(
      function(s)
        h = ui.form(s)
        return h
      end,
      spec {
        on_change = function(id, v)
          changes[#changes + 1] = { id, v }
        end,
        on_submit = function(v)
          got = v
        end,
      },
      function(hh)
        screen(hh, "Autosave")
        screen(hh, "[x] on")
        screen(hh, "‹ safe ›")
        send(hh, "j ") -- toggle
        screen(hh, "[ ] off")
        send(hh, "j\r") -- choice: next
        screen(hh, "‹ paranoid ›")
        send(hh, "j\r") -- number: edit
        send(hh, "\127\127") -- clear
        send(hh, "42\r")
        screen(hh, "at most 10")
        send(hh, "\127\127\0067") -- backspace x2 (the typed 42), then 7
        send(hh, "\r")
        wait("the number to be kept", function()
          return #changes >= 3
        end)
        send(hh, "\19") -- ^S
        wait("on_submit", function()
          return got ~= nil
        end)
      end
    )
    eq({ { "auto", false }, { "mode", "paranoid" }, { "retries", 7 } }, changes)
    eq({ name = "opentui", auto = false, mode = "paranoid", retries = 7 }, got)
    ended(h, job)
  end)

  it("Esc outside an edit cancels: no on_submit, reason quit", function()
    local got, closed = nil, nil
    local h
    local job = with_window(
      function(s)
        h = ui.form(s)
        return h
      end,
      spec {
        on_submit = function(v)
          got = v
        end,
        on_close = function(r)
          closed = r
        end,
      },
      function(hh)
        screen(hh, "Retries")
        send(hh, "\27")
        wait("on_close", function()
          return closed ~= nil
        end)
      end
    )
    eq(nil, got)
    eq("quit", closed)
    ended(h, job)
  end)
end)
