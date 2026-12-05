--- Validation of the confirm, input and form specs: field-path errors, the local copy that keeps
--- callbacks, the wire form without functions, patches, the size estimate. Pure: no windows.
local dialog = require "opentui.dialog"
local root = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h:h:h")

--- A TS fixture (JSON) as the Lua spec a plugin would have written.
local function fixture(name)
  local fh = assert(io.open(root .. "/ts/test/fixtures/" .. name, "r"))
  local data = vim.json.decode(fh:read "*a")
  fh:close()
  data.kind = nil
  -- `has_validate: true` on the wire is a `validate` function in the spec.
  for k, v in pairs(vim.deepcopy(data)) do
    local name = k:match "^has_(.+)$"
    if name then
      data[k] = nil
      data[name] = v and function() end or nil
    end
  end
  return data
end

local function raises(kind, spec, path)
  local ok_, err = pcall(dialog.normalize, kind, spec)
  eq(false, ok_, "should have raised")
  ok(tostring(err):find(path, 1, true), ("expected %q in: %s"):format(path, tostring(err)))
  return tostring(err)
end

local function confirm(extra)
  return vim.tbl_extend("force", {
    title = "Discard",
    lines = { "one" },
    choices = { { key = "y", label = "discard" }, { key = "n", label = "keep", default = true } },
  }, extra or {})
end

describe("confirm spec", function()
  it("accepts the shared fixture and fills the defaults", function()
    local norm = dialog.normalize("confirm", fixture "confirm_danger.json")
    eq("confirm", norm.kind)
    eq(true, norm.danger)
    eq(3, #norm.lines)
    eq("auto", norm.renderer)
    local min = dialog.normalize("confirm", { choices = { { key = "y", label = "ok" } } })
    eq({}, min.lines)
    eq(false, min.danger)
    ok(min.id:find "^opentui%.confirm#%d+$", min.id)
  end)

  it("an unnamed dialog gets its own id, so two never replace each other", function()
    local a = dialog.normalize("confirm", confirm())
    local b = dialog.normalize("confirm", confirm())
    ok(a.id ~= b.id)
  end)

  it("raises with the field path", function()
    raises("confirm", "x", "spec: expected a table")
    raises("confirm", { choices = nil }, "choices: expected a non-empty list")
    raises("confirm", { choices = {} }, "choices: expected a non-empty list")
    raises("confirm", confirm { lines = { "a", 3 } }, "lines[2]: expected")
    raises("confirm", confirm { choices = { { key = "y" } } }, "choices[1].label")
    raises("confirm", confirm { choices = { { label = "x" } } }, "choices[1].key")
    raises("confirm", confirm { title = 4 }, "title: expected")
    raises("confirm", confirm { on_choice = "no" }, "on_choice: expected function")
    raises("confirm", confirm { renderer = "gpu" }, "renderer:")
    raises("confirm", confirm { width = -1 }, "width: expected a number > 0")
  end)

  it("rejects unknown fields (a typo is an error)", function()
    raises("confirm", confirm { choises = {} }, "spec.choises: unknown field")
    raises("confirm", confirm { choices = { { key = "y", label = "x", dangre = true } } }, "choices[1].dangre")
    raises("confirm", confirm { keyz = {} }, "spec.keyz: unknown field")
  end)

  it("choice keys: supported notation, not a navigation key, unique, one default", function()
    raises("confirm", confirm { choices = { { key = "<F5>", label = "x" } } }, "choices[1].key: unsupported key")
    for _, k in ipairs { "j", "k", "<CR>", "<Esc>", "<Down>", "<Up>" } do
      raises("confirm", confirm { choices = { { key = k, label = "x" } } }, "cannot answer it")
    end
    raises(
      "confirm",
      confirm { choices = { { key = "y", label = "a" }, { key = "y", label = "b" } } },
      "choices[2].key: duplicate"
    )
    raises(
      "confirm",
      confirm { choices = { { key = "y", label = "a", default = true }, { key = "n", label = "b", default = true } } },
      "choices[2].default: only one choice"
    )
    -- q, <Space>, h, l and <Tab> do nothing in a confirm, so a choice may take them
    dialog.normalize(
      "confirm",
      confirm { choices = { { key = "h", label = "a" }, { key = "l", label = "b" }, { key = "<Tab>", label = "c" } } }
    )
    dialog.normalize(
      "confirm",
      confirm { choices = { { key = "q", label = "quit" }, { key = "<Space>", label = "go" } } }
    )
  end)

  it("danger is the choice's own flag, else every non-default choice of a danger dialog", function()
    local norm = dialog.normalize("confirm", confirm { danger = true })
    eq({ true, false }, { dialog.is_danger(norm, norm.choices[1]), dialog.is_danger(norm, norm.choices[2]) })
    local calm = dialog.normalize("confirm", confirm())
    eq(false, dialog.is_danger(calm, calm.choices[1]))
    local own = dialog.normalize(
      "confirm",
      confirm {
        danger = true,
        choices = { { key = "y", label = "a", danger = false }, { key = "n", label = "b", danger = true } },
      }
    )
    eq({ false, true }, { dialog.is_danger(own, own.choices[1]), dialog.is_danger(own, own.choices[2]) })
  end)

  it("the wire form has no functions and the same choices", function()
    local norm = dialog.normalize("confirm", confirm { on_choice = function() end, on_close = function() end })
    local w = dialog.wire(norm)
    eq("confirm", w.kind)
    eq(true, w.has_on_choice)
    ok(not vim.json.encode(w):find "function", "no function on the wire")
    eq({ "y", "n" }, { w.choices[1].key, w.choices[2].key })
    eq(true, w.choices[2].default)
    eq(nil, dialog.wire(dialog.normalize("confirm", confirm { lines = {} })).lines, "an empty list is left out")
  end)
end)

describe("input spec", function()
  it("accepts the shared fixture; defaults", function()
    local norm = dialog.normalize("input", fixture "input_demo.json")
    eq("feature/", norm.default)
    eq(false, norm.secret)
    local w = dialog.wire(norm)
    eq({ true, true, false }, { w.has_validate, w.has_complete, w.has_on_submit })
    ok(not vim.json.encode(w):find "function")
  end)

  it("raises with the field path", function()
    raises("input", { prompt = 1 }, "prompt: expected string")
    raises("input", { default = "a\nb" }, "default: expected one line")
    raises("input", { validate = "x" }, "validate: expected function")
    raises("input", { complete = {} }, "complete: expected function")
    raises("input", { on_submit = 1 }, "on_submit: expected function")
    raises("input", { secret = "yes" }, "secret: expected boolean")
    raises("input", { promt = "x" }, "spec.promt: unknown field")
  end)

  it("a secret is never completed", function()
    raises("input", { secret = true, complete = function() end }, "complete: a secret is never completed")
  end)

  it("keeps the callbacks in the local copy", function()
    local fn = function() end
    local norm = dialog.normalize("input", { validate = fn, complete = fn, on_submit = fn })
    eq(fn, norm.validate)
    eq(fn, norm.complete)
    eq(fn, norm.on_submit)
  end)
end)

local function form(fields, extra)
  return vim.tbl_extend("force", { fields = fields }, extra or {})
end

describe("form spec", function()
  it("accepts the shared fixture and gives every type its value", function()
    local norm = dialog.normalize("form", fixture "form_demo.json")
    eq(
      { "opentui", true, "safe", 3 },
      vim.tbl_map(function(f)
        return f.value
      end, norm.fields)
    )
    local bare = dialog.normalize(
      "form",
      form {
        { id = "t", label = "T" },
        { id = "b", label = "B", type = "toggle" },
        { id = "c", label = "C", type = "choice", choices = { "x", "y" } },
        { id = "n", label = "N", type = "number" },
      }
    )
    eq(
      { "text", "toggle", "choice", "number" },
      vim.tbl_map(function(f)
        return f.type
      end, bare.fields)
    )
    eq(
      { "", false, "x", 0 },
      vim.tbl_map(function(f)
        return f.value
      end, bare.fields)
    )
  end)

  it("raises with the field path", function()
    raises("form", {}, "fields: expected a non-empty list")
    raises("form", { fields = {} }, "fields: expected a non-empty list")
    raises("form", form { { label = "x" } }, "fields[1].id")
    raises("form", form { { id = "a" } }, "fields[1].label")
    raises("form", form { { id = "a", label = "A", type = "slider" } }, "fields[1].type: expected one of")
    raises("form", form { { id = "a", label = "A" }, { id = "a", label = "B" } }, "fields[2].id: duplicate field id")
    raises("form", form { { id = "a", label = "A", value = 3 } }, "fields[1].value: expected string")
    raises(
      "form",
      form { { id = "a", label = "A", type = "toggle", value = "on" } },
      "fields[1].value: expected boolean"
    )
    raises(
      "form",
      form { { id = "a", label = "A", type = "number", value = "3" } },
      "fields[1].value: expected a number"
    )
    raises(
      "form",
      form { { id = "a", label = "A", type = "number", value = 0 / 0 } },
      "fields[1].value: expected a number"
    )
    raises("form", form { { id = "a", label = "A", on = 1 } }, "fields[1].on: unknown field")
    raises("form", form({ { id = "a", label = "A" } }, { on_submit = true }), "on_submit: expected function")
  end)

  it("choice fields need choices, and the value must be one of them", function()
    raises("form", form { { id = "a", label = "A", type = "choice" } }, "fields[1].choices: expected a non-empty list")
    raises("form", form { { id = "a", label = "A", type = "choice", choices = {} } }, "fields[1].choices")
    raises("form", form { { id = "a", label = "A", type = "choice", choices = { "x", 2 } } }, "choices[2]: expected")
    raises(
      "form",
      form { { id = "a", label = "A", type = "choice", choices = { "x" }, value = "z" } },
      'fields[1].value: "z" is not one of'
    )
    raises(
      "form",
      form { { id = "a", label = "A", type = "text", choices = { "x" } } },
      "fields[1].choices: only for type choice"
    )
  end)

  it("number fields: min and max, value inside them", function()
    raises("form", form { { id = "a", label = "A", type = "number", min = "1" } }, "fields[1].min: expected a number")
    raises("form", form { { id = "a", label = "A", type = "number", min = 5, max = 1 } }, "fields[1].max: below min")
    raises(
      "form",
      form { { id = "a", label = "A", type = "number", max = 5, value = 9 } },
      "fields[1].value: 9 is outside"
    )
    raises("form", form { { id = "a", label = "A", type = "toggle", min = 1 } }, "fields[1].min: only for type number")
    local n = dialog.normalize("form", form { { id = "a", label = "A", type = "number", min = 2, max = 9 } })
    eq(2, n.fields[1].value, "an unset value starts at the nearest end of the range")
  end)

  it("clean_values checks every field's type and range", function()
    local norm = dialog.normalize("form", fixture "form_demo.json")
    local good = { name = "x", auto = false, mode = "fast", retries = 4 }
    eq(good, dialog.clean_values(norm, good))
    local _, err = dialog.clean_values(norm, { name = "x", auto = false, mode = "fast" })
    eq("values.retries: missing", err)
    _, err = dialog.clean_values(norm, { name = "x", auto = "no", mode = "fast", retries = 4 })
    ok(err:find "values.auto: expected a boolean", err)
    _, err = dialog.clean_values(norm, { name = "x", auto = true, mode = "nope", retries = 4 })
    ok(err:find "values.mode", err)
    _, err = dialog.clean_values(norm, { name = "x", auto = true, mode = "fast", retries = 99 })
    ok(err:find "values.retries: 99 is outside", err)
    _, err = dialog.clean_values(norm, "x")
    ok(err:find "expected a table", err)
  end)

  it("patch ops: title and values, validated like the spec, applied to the local copy", function()
    local norm = dialog.normalize("form", fixture "form_demo.json")
    eq(
      { { path = "values", value = { auto = false, mode = "fast" } } },
      dialog.patch_ops(norm, { values = { auto = false, mode = "fast" } })
    )
    eq(false, norm.fields[2].value)
    eq({}, dialog.patch_ops(norm, { title = "New" }))
    eq("New", norm.title)
    local ok_, err = pcall(dialog.patch_ops, norm, { values = { nope = 1 } })
    eq(false, ok_)
    ok(err:find("patch.values.nope: no such field", 1, true), err)
    ok_, err = pcall(dialog.patch_ops, norm, { values = { retries = 99 } })
    eq(false, ok_)
    ok(err:find("patch.values.retries", 1, true), err)
    ok_, err = pcall(dialog.patch_ops, norm, { sections = {} })
    eq(false, ok_)
    ok(err:find("patch.sections: unknown field", 1, true), err)
    local c = dialog.normalize("confirm", confirm())
    ok_, err = pcall(dialog.patch_ops, c, { values = {} })
    eq(false, ok_)
    ok(err:find("patch.values: unknown field", 1, true), err)
  end)

  it("the wire form has no functions", function()
    local fn = function() end
    local w =
      dialog.wire(dialog.normalize("form", form({ { id = "a", label = "A" } }, { on_change = fn, on_submit = fn })))
    eq({ true, true }, { w.has_on_change, w.has_on_submit })
    ok(not vim.json.encode(w):find "function")
  end)
end)

describe("dialog estimate", function()
  it("fits the content", function()
    local c = dialog.normalize("confirm", confirm { lines = { "x", "y" } })
    local w, h = dialog.estimate(c)
    ok(w >= 34 and h == 1 + 2 + 1 + 2, ("%d x %d"):format(w, h))
    local long = dialog.normalize("confirm", confirm { lines = { ("w"):rep(60) } })
    ok((dialog.estimate(long)) >= 64)
    local iw, ih = dialog.estimate(dialog.normalize("input", { prompt = "p" }))
    ok(iw >= 44 and ih == 4)
    local _, ih2 = dialog.estimate(dialog.normalize("input", {}))
    eq(3, ih2)
    local _, fh = dialog.estimate(dialog.normalize("form", fixture "form_demo.json"))
    eq(5, fh)
  end)
end)
