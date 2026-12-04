--- ui.confirm.sync with no UI attached (nvim --headless, a script, CI): there is nobody to answer,
--- so it must not wait. It answers with the default choice's key (nil when no choice is the
--- default), calls on_choice with it, opens no window and starts no process.
local ui = require "opentui.ui"
local session_mod = require "opentui.session"

local function spec(extra)
  return vim.tbl_extend("force", {
    id = "hl.confirm",
    title = "Discard",
    choices = { { key = "y", label = "yes" }, { key = "n", label = "no", default = true } },
  }, extra or {})
end

describe("ui.confirm.sync without a UI", function()
  it("this test run has no UI", function()
    eq(0, #vim.api.nvim_list_uis())
    eq(false, ui.has_ui())
  end)

  for _, renderer in ipairs { "opentui", "popup", "auto" } do
    it(("returns the default choice's key at once (renderer %s)"):format(renderer), function()
      local wins, started = #vim.api.nvim_list_wins(), os.clock()
      eq("n", ui.confirm.sync(spec { renderer = renderer }))
      ok(os.clock() - started < 1, "it waited")
      eq(wins, #vim.api.nvim_list_wins(), "no window was opened")
      eq(0, session_mod.count())
      eq(nil, ui.open_lists["hl.confirm"])
    end)
  end

  it("is nil when no choice is the default", function()
    eq(nil, ui.confirm.sync(spec { choices = { { key = "y", label = "yes" }, { key = "n", label = "no" } } }))
  end)

  it("calls the spec's own on_choice with the same answer, once", function()
    local got = {}
    local key = ui.confirm.sync(spec {
      on_choice = function(k)
        got[#got + 1] = k or "nil"
      end,
    })
    eq("n", key)
    eq({ "n" }, got)
  end)

  it("still raises on a bad spec, with the field path", function()
    local ok_, err = pcall(ui.confirm.sync, { choices = {} })
    eq(false, ok_)
    ok(tostring(err):find("choices", 1, true), err)
  end)

  it("waits as before when a UI is attached (the hook says so)", function()
    local fake = require("fake_host").rig()
    local answered
    vim.defer_fn(function()
      local h = ui.open_lists["hl.confirm"]
      if h then
        h:close()
      end
    end, 30)
    answered = ui.confirm.sync(spec())
    eq(nil, answered, "closing the window answers nil")
    fake.done()
  end)
end)
