--- ui.input history: the store (per id, newest first, capped, atomic) and the spec field.
local history = require "opentui.history"
local dialog = require "opentui.dialog"

local function state_dir()
  return vim.fs.joinpath(vim.fn.stdpath "state", "opentui", "history")
end

describe("history store", function()
  it("keeps entries newest first, moves a repeat up, and survives a reload", function()
    history.add("t-order", "one")
    history.add("t-order", "two")
    history.add("t-order", "one")
    eq({ "one", "two" }, history.load "t-order")
    ok(vim.uv.fs_stat(vim.fs.joinpath(state_dir(), "t-order.json")))
  end)

  it("caps the list at 100 and leaves no temp file behind", function()
    for i = 1, 105 do
      history.add("t-cap", "e" .. i)
    end
    local list = history.load "t-cap"
    eq(100, #list)
    eq("e105", list[1])
    eq("e6", list[100])
    for name in vim.fs.dir(state_dir()) do
      ok(not name:find("%.tmp$"), name)
    end
  end)

  it("ignores empty or multi-line text, a bad id and a damaged file", function()
    eq(false, history.add("t-bad", ""))
    eq(false, history.add("t-bad", "a\nb"))
    eq(false, history.add("../evil", "x"))
    eq({}, history.load "../evil")
    vim.fn.mkdir(state_dir(), "p")
    local f = assert(io.open(vim.fs.joinpath(state_dir(), "t-broken.json"), "w"))
    f:write "{not json"
    f:close()
    eq({}, history.load "t-broken")
    eq(true, history.add("t-broken", "ok"))
    eq({ "ok" }, history.load "t-broken")
  end)
end)

describe("input history field", function()
  it("an id loads the saved entries onto the wire; a list is used as given", function()
    history.add("t-spec", "alpha")
    local n = dialog.normalize("input", { prompt = "p", history = "t-spec" })
    eq({ "alpha" }, dialog.wire(n).history)
    local l = dialog.normalize("input", { prompt = "p", history = { "x", "y", "x" } })
    eq({ "x", "y" }, dialog.wire(l).history)
    eq(nil, dialog.wire(dialog.normalize("input", { prompt = "p", history = "t-empty" })).history)
    eq(true, require("opentui.ui").features.input_history)
  end)

  it("refuses a secret, a bad id and a wrong type with the field path", function()
    for _, spec in ipairs {
      { secret = true, history = "x" },
      { history = "a/b" },
      { history = 3 },
    } do
      local ok_, e = pcall(dialog.normalize, "input", spec)
      ok(not ok_ and tostring(e):find("history", 1, true), tostring(e))
    end
  end)
end)
