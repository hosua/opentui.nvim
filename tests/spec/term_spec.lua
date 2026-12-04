local term = require "opentui.term"
local legend = require "popup.legend"

describe("term", function()
  it("md has a legend, other commands do not", function()
    ok(term.legend_for { "md", "view" })
    eq(nil, term.legend_for { "run", "x.tsx" })
  end)

  it("the legend uses text keys the border can carry, and every entry has a description", function()
    for _, e in ipairs(term.LEGENDS.md) do
      ok(not e[1]:find "<", "Vim notation in legend key " .. e[1])
      ok(#e[2] > 0)
    end
    local chunks, width = legend.footer(term.LEGENDS.md)
    ok(#chunks > 0 and width > 20)
  end)

  it("popup_check passes with the installed popup.nvim", function()
    local ok_, why = term.popup_check()
    ok(ok_, why)
  end)

  it("a popup.nvim without legend.footer is reported with the minimum commit, not a crash", function()
    local real = package.loaded["popup.legend"]
    package.loaded["popup.legend"] = {}
    local ok_, why = term.popup_check()
    local seen
    local notify = vim.notify
    vim.notify = function(msg)
      seen = msg
    end
    local f = term.open { args = { "md", "view" }, title = "x" }
    vim.notify = notify
    package.loaded["popup.legend"] = real
    eq(false, ok_)
    ok(why:find "e078ff7", why)
    eq(nil, f)
    ok(seen and seen:find "too old", tostring(seen))
  end)

  it("job_env is nil when there is nothing to set (jobstart rejects an empty env with E475)", function()
    eq(nil, term.job_env(nil, false, nil))
    eq(nil, term.job_env({}, false, nil))
  end)

  it("job_env sets COLORTERM only with termguicolors, the legend file when given, and lets callers override", function()
    eq({ COLORTERM = "truecolor" }, term.job_env(nil, true, nil))
    eq({ OPENTUI_NVIM_LEGEND = "/tmp/l" }, term.job_env(nil, false, "/tmp/l"))
    eq({ COLORTERM = "24bit", A = "1" }, term.job_env({ COLORTERM = "24bit", A = "1" }, true, nil))
  end)

  it("jobstart accepts what job_env returns when termguicolors is off", function()
    local env = term.job_env(nil, false, nil)
    local out = {}
    local id = vim.fn.jobstart({ "true" }, {
      env = env,
      on_exit = function(_, code)
        out.code = code
      end,
    })
    ok(id > 0, "jobstart failed: " .. tostring(id))
    vim.wait(3000, function()
      return out.code ~= nil
    end)
    eq(0, out.code)
  end)

  it("set_title swaps the title group between normal and danger without touching the rest", function()
    local build = require "opentui.build"
    local real = build.bin
    build.bin = function()
      return "sleep"
    end
    local _, ctl = term.open { args = { "5" }, title = "Diff" }
    build.bin = real
    ok(ctl, "a float")
    local function wh()
      return vim.wo[ctl.float.win].winhighlight
    end
    ok(wh():find("FloatTitle:OpenTUITitle", 1, true) and not wh():find("OpenTUITitleDanger", 1, true), wh())
    local before = wh():gsub("FloatTitle:%w+", "")
    ctl.set_title("Discard?", true)
    ok(wh():find("FloatTitle:OpenTUITitleDanger", 1, true), wh())
    eq(before, (wh():gsub("FloatTitle:%w+", "")))
    ok(vim.api.nvim_win_get_config(ctl.float.win).title[1][1]:find("Discard?", 1, true))
    -- nil keeps the colour, false clears it, the title text is kept when nil
    ctl.set_title("Still", nil)
    ok(wh():find("OpenTUITitleDanger", 1, true), wh())
    ctl.set_title(nil, false)
    ok(not wh():find("OpenTUITitleDanger", 1, true), wh())
    ok(vim.api.nvim_win_get_config(ctl.float.win).title[1][1]:find("Still", 1, true))
    ctl.stop()
    -- the job's exit closes the float and drops its theme subscription
    vim.wait(3000, function()
      return not require("popup.float").is_open(ctl.float)
    end)
  end)

  it("a window opened as danger starts with the danger title", function()
    local build = require "opentui.build"
    local real = build.bin
    build.bin = function()
      return "sleep"
    end
    local _, ctl = term.open { args = { "5" }, title = "Delete", danger = true }
    build.bin = real
    ok(vim.wo[ctl.float.win].winhighlight:find("FloatTitle:OpenTUITitleDanger", 1, true))
    ctl.set_title(nil, false)
    ok(not vim.wo[ctl.float.win].winhighlight:find("OpenTUITitleDanger", 1, true))
    ctl.stop()
    -- the job's exit closes the float and drops its theme subscription
    vim.wait(3000, function()
      return not require("popup.float").is_open(ctl.float)
    end)
  end)

  local function text(chunks)
    local t = {}
    for _, c in ipairs(chunks) do
      t[#t + 1] = c[1]
    end
    return table.concat(t)
  end

  describe("explicit width", function()
    local LEGEND = {
      { "j/k", "move" },
      { "/", "search" },
      { "n/N", "next match" },
      { "<Tab>", "switch pane" },
      { "x", "a long action name" },
      { "q", "close" },
    }
    local function open(extra)
      local build = require "opentui.build"
      local real = build.bin
      build.bin = function()
        return "sleep"
      end
      local o = vim.tbl_extend("force", { args = { "5" }, title = "L", legend = LEGEND }, extra)
      local _, ctl = term.open(o)
      build.bin = real
      ok(ctl, "a float")
      local cfg = vim.api.nvim_win_get_config(ctl.float.win)
      local footer = ""
      for _, c in ipairs(cfg.footer or {}) do
        footer = footer .. c[1]
      end
      ctl.stop()
      vim.wait(3000, function()
        return not require("popup.float").is_open(ctl.float)
      end)
      return cfg, footer
    end

    it("keeps a width smaller than the legend, trims the legend and keeps the close key", function()
      local cfg, footer = open { width = 30, explicit_width = true }
      eq(30, cfg.width)
      ok(footer:find("close", 1, true), footer)
      ok(not footer:find("a long action name", 1, true), footer)
    end)

    it("without an explicit width the window grows to fit the legend", function()
      local cfg, footer = open { width = 30 }
      ok(cfg.width > 30, cfg.width)
      ok(footer:find("switch pane", 1, true), footer)
      ok(footer:find("close", 1, true), footer)
    end)
  end)

  describe("trim", function()
    local md = term.LEGENDS.md

    it("keeps every entry when the legend fits", function()
      local chunks, used = term.trim(md, 200)
      for _, e in ipairs(md) do
        ok(text(chunks):find(e[1], 1, true), e[1])
      end
      ok(used <= 200)
    end)

    it("drops entries from the end but always keeps the last (quit) one, within the width", function()
      for _, w in ipairs { 90, 80, 60, 40, 30, 20 } do
        local chunks, used = term.trim(md, w)
        local t = text(chunks)
        ok(t:find("q/Esc quit", 1, true), ("quit key lost at width %d: %q"):format(w, t))
        ok(used <= w, ("width %d: footer is %d cells (%q)"):format(w, used, t))
      end
    end)

    it("the first entries survive longest and the order is kept", function()
      local t = text((term.trim(md, 60)))
      ok(t:find("j/k move", 1, true))
      ok(t:find("j/k move", 1, true) < t:find("q/Esc", 1, true))
      ok(not t:find("n/N next", 1, true), t)
    end)

    it("narrower widths never show more than wider ones", function()
      local last = math.huge
      for w = 100, 15, -5 do
        local _, used = term.trim(md, w)
        ok(used <= last)
        last = used
      end
    end)

    it("a width too small for even the last entry still returns it (nvim clips the border)", function()
      local chunks = term.trim(md, 5)
      ok(text(chunks):find("q/Esc quit", 1, true))
    end)

    it("an empty legend gives no footer, one entry is kept whole", function()
      eq(nil, (term.trim({}, 50)))
      ok(text((term.trim({ { "q", "quit" } }, 3))):find("q quit", 1, true))
    end)

    it("draws keys and descriptions with their guarded groups at any width", function()
      for _, w in ipairs { 60, 200 } do
        local chunks = term.trim(md, w)
        eq("OpenTUILegendKey", chunks[2][2])
        eq("OpenTUILegendDesc", chunks[3][2])
      end
    end)
  end)
end)
