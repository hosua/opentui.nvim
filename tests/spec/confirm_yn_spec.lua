--- ui.confirm.yn and ui.confirm.ync: a quick [y/n] or [y/n/c] question, default No.
local ui = require "opentui.ui"
local dialog = require "opentui.dialog"
local fake = require "fake_host"

local function raises(fn, want)
  local ok_, err = pcall(fn)
  eq(false, ok_, "should have raised")
  ok(tostring(err):find(want, 1, true), ("expected %q in: %s"):format(want, tostring(err)))
end

local function hello(rec)
  local id = rec.opts.env.OPENTUI_NVIM_SESSION
  rec.peer(id, "hello", { protocol = 1, binary_version = "0.1.0", kind = "host", chan = 5 })
  rec.peer(id, "event", { action = "ready" })
  return id
end

describe("ui.confirm.yn", function()
  it("is a y/n question whose default is No, titled Confirm", function()
    local rec = fake.rig()
    ui.confirm.yn("Delete 3 files?", function() end)
    hello(rec)
    local spec = rec.last("mount").payload.spec
    eq("confirm", spec.kind)
    eq("Confirm", spec.title)
    eq({ "Delete 3 files?" }, spec.lines)
    eq(2, #spec.choices)
    eq("y", spec.choices[1].key)
    eq("n", spec.choices[2].key)
    eq(true, spec.choices[2].default)
    eq(nil, spec.choices[1].default)
    rec.done()
  end)

  it("ync adds Cancel, still defaulting to No", function()
    local rec = fake.rig()
    ui.confirm.ync("Save first?", function() end, { title = "Quit" })
    hello(rec)
    local spec = rec.last("mount").payload.spec
    eq("Quit", spec.title)
    eq(
      { "y", "n", "c" },
      vim.tbl_map(function(c)
        return c.key
      end, spec.choices)
    )
    eq(true, spec.choices[2].default)
    rec.done()
  end)

  it("a list is its lines; opts carry level and the rest of ui.confirm", function()
    local rec = fake.rig()
    ui.confirm.yn({ "a.lua", "b.lua" }, nil, { level = "danger", id = "yn.test", width = 50 })
    eq("danger", rec.opts.level)
    hello(rec)
    eq({ "a.lua", "b.lua" }, rec.last("mount").payload.spec.lines)
    eq("yn.test", rec.last("mount").payload.spec.id)
    rec.done()
  end)

  it("the answer is the key; Esc and a closed window answer nil", function()
    local rec = fake.rig()
    local got = {}
    ui.confirm.yn("Sure?", function(choice)
      got[#got + 1] = choice or "nil"
    end, { id = "yn.a" })
    local id = hello(rec)
    rec.peer(id, "event", { action = "choice", value = "y" })
    eq({ "y" }, got)
    rec.done()

    local rec2 = fake.rig()
    local got2 = {}
    local h = ui.confirm.ync("Sure?", function(choice)
      got2[#got2 + 1] = choice or "nil"
    end, { id = "yn.b" })
    hello(rec2)
    h:close()
    rec2.done()
    eq({ "nil" }, got2)
  end)

  it("works in the popup fallback: y, n, c answer", function()
    for _, key in ipairs { "y", "n", "c" } do
      local got
      local h = ui.confirm.ync("Sure?", function(choice)
        got = choice
      end, { renderer = "popup", id = "yn.fb" })
      vim.api.nvim_set_current_win(h.fallback.win())
      vim.api.nvim_feedkeys(key, "x", false)
      vim.wait(500, function()
        return got ~= nil
      end)
      eq(key, got)
      eq(false, h:is_open())
    end
  end)

  it("the default choice is the one confirm.sync returns without a UI", function()
    eq(
      "n",
      ui.confirm.sync {
        title = "Q",
        choices = { { key = "y", label = "yes" }, { key = "n", label = "no", default = true } },
      }
    )
  end)

  it("raises with the field path", function()
    raises(function()
      ui.confirm.yn(5)
    end, "message: expected a string or a list of strings")
    raises(function()
      ui.confirm.yn("x", nil, { choices = {} })
    end, "opts.choices: not an option of confirm.yn")
    raises(function()
      ui.confirm.ync("x", nil, { on_choice = function() end })
    end, "opts.on_choice: not an option of confirm.ync")
    raises(function()
      ui.confirm.yn("x", nil, { level = "loud" })
    end, "level: expected")
    raises(function()
      ui.confirm.yn("x", nil, 3)
    end, "opts: expected a table")
  end)

  it("a choice key stays valid: the keys of yn and ync are not reserved", function()
    eq(
      nil,
      select(
        2,
        dialog.check("confirm", {
          choices = { { key = "y", label = "yes" }, { key = "c", label = "cancel" } },
        })
      )
    )
  end)
end)

describe("ui.confirm.yn folds case", function()
  it("sets fold_case on the wire; a plain confirm does not", function()
    local rec = fake.rig()
    ui.confirm.yn("Sure?", function() end, { id = "yn.fold" })
    hello(rec)
    eq(true, rec.last("mount").payload.spec.fold_case)
    rec.done()
    local rec2 = fake.rig()
    ui.confirm { id = "yn.plain", choices = { { key = "y", label = "yes" } } }
    hello(rec2)
    eq(nil, rec2.last("mount").payload.spec.fold_case)
    rec2.done()
  end)
end)
