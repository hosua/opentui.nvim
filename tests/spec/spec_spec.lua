local specs = require "opentui.spec"

local function base()
  return {
    id = "t.list",
    title = "Title",
    sections = {
      {
        id = "a",
        title = "A",
        rows = {
          { id = "r1", label = "one", hint = "first", data = { secret = 1 } },
          { id = "r2", label = "two", hl = "warn", mode = "n", lhs = "<leader>x" },
        },
      },
      { id = "b", title = "B", rows = {} },
    },
  }
end

local function bad(mutate, expect_path, expect_msg)
  local s = base()
  mutate(s)
  local norm, err = specs.check(s)
  eq(nil, norm)
  ok(err:find(expect_path, 1, true) == 1, ("error should start with %q, got %q"):format(expect_path, err))
  if expect_msg then
    ok(err:find(expect_msg, 1, true), ("error should mention %q, got %q"):format(expect_msg, err))
  end
end

describe("spec validation", function()
  it("accepts a minimal spec and fills the defaults", function()
    local n = specs.normalize(base())
    eq("auto", n.columns)
    eq("auto", n.renderer)
    eq(false, n.multi)
    eq(false, n.search)
    eq({}, n.keys)
  end)

  it('search: true and "jump" jump, "filter" filters, anything else is refused', function()
    for _, v in ipairs { true, "jump" } do
      local n = specs.normalize(vim.tbl_extend("force", base(), { search = v }))
      eq(true, n.search)
      eq(nil, n.search_mode)
      eq(nil, specs.wire(n).search_mode)
    end
    local f = specs.normalize(vim.tbl_extend("force", base(), { search = "filter" }))
    eq(true, f.search)
    eq("filter", f.search_mode)
    eq(
      { search = true, search_mode = "filter" },
      { search = specs.wire(f).search, search_mode = specs.wire(f).search_mode }
    )
    eq(false, specs.normalize(vim.tbl_extend("force", base(), { search = false })).search)
    bad(function(s)
      s.search = "fuzzy"
    end, "search: expected true, false", '"fuzzy"')
    bad(function(s)
      s.search = 1
    end, "search: expected true, false")
  end)

  it("raises with the field path", function()
    bad(function(s)
      s.sections[1].rows[2].id = nil
    end, "sections[1].rows[2].id: expected non-empty string, got nil")
    bad(function(s)
      s.id = nil
    end, "id: expected non-empty string")
    bad(function(s)
      s.sections[2].title = 5
    end, "sections[2].title: expected string, got number")
    bad(function(s)
      s.sections = "x"
    end, "sections: expected a list")
    bad(function(s)
      s.sections[1].rows[1].label = function() end
    end, "sections[1].rows[1].label: expected string, got function")
    bad(function(s)
      s.columns = 3
    end, "columns: expected")
    bad(function(s)
      s.renderer = "html"
    end, "renderer:")
    bad(function(s)
      s.width = -1
    end, "width:")
    bad(function(s)
      s.on_select = "nope"
    end, "on_select: expected function, got string")
    bad(function(s)
      s.sections[1].rows = nil
    end, "sections[1].rows:")
  end)

  it("rejects unknown fields (a typo is an error, not a silent no-op)", function()
    bad(function(s)
      s.colums = 2
    end, "spec.colums: unknown field")
    bad(function(s)
      s.sections[1].rows[1].labell = "x"
    end, "sections[1].rows[1].labell: unknown field")
  end)

  it("row ids are required and unique across all sections", function()
    bad(function(s)
      s.sections[2].rows = { { id = "r1", label = "dup" } }
    end, 'sections[2].rows[1].id: duplicate row id "r1"', "sections[1].rows[1]")
    bad(function(s)
      s.sections[1].rows[1].id = ""
    end, "sections[1].rows[1].id:")
  end)

  it("section ids are unique", function()
    bad(function(s)
      s.sections[2].id = "a"
    end, "sections[2].id: duplicate section id")
  end)

  it("hl is a token, never a highlight group name or a hex colour", function()
    bad(function(s)
      s.sections[1].rows[1].hl = "DiagnosticError"
    end, "sections[1].rows[1].hl: unknown token", "a highlight group name is not allowed")
    bad(function(s)
      s.sections[1].rows[1].hl = "#ff0000"
    end, "sections[1].rows[1].hl: unknown token")
    local n = specs.normalize(base())
    eq("warn", n.sections[1].rows[2].hl)
  end)

  it("keys: notation, reserved keys, priority", function()
    local s = base()
    s.keys = {
      { key = "t", desc = "tag", action = "tag" },
      { key = "<C-x>", desc = "x", action = "x", priority = 3, danger = true },
    }
    local n = specs.normalize(s)
    eq(2, #n.keys)
    bad(function(t)
      t.keys = { { key = "j", desc = "x", action = "x" } }
    end, 'keys[1].key: "j" is a standard navigation key')
    bad(function(t)
      t.keys = { { key = "<Bogus>", desc = "x", action = "x" } }
    end, "keys[1].key: unsupported key")
    bad(function(t)
      t.keys = { { key = "t", desc = "x" } }
    end, "keys[1].action:")
    bad(function(t)
      t.keys = { { key = "t", desc = "x", action = "x", priority = 0 } }
    end, "keys[1].priority:")
    bad(function(t)
      t.multi = true
      t.keys = { { key = "<Space>", desc = "mark", action = "mark" } }
    end, "keys[1].key:")
    s = base()
    s.keys = { { key = "<Space>", desc = "pick", action = "pick" } }
    specs.normalize(s) -- Space is free without multi
  end)

  it("accepts popup.list_menu's shape as aliases", function()
    local n = specs.normalize {
      id = "legacy",
      title = "Legacy",
      header = { "a line", { text = "careful", level = "warn" } },
      groups = {
        {
          title = "Installed",
          hide_count = false,
          items = { { id = "stylua", label = "stylua", hint = "lua", mark = true, level = "error" } },
        },
      },
    }
    eq({ "a line", "careful" }, n.intro)
    eq("group1", n.sections[1].id)
    eq(true, n.sections[1].rows[1].marked)
    eq("danger", n.sections[1].rows[1].hl)
  end)

  it("a section may be `loading` until patched", function()
    local s = base()
    s.sections[2].rows = "loading"
    eq("loading", specs.normalize(s).sections[2].rows)
  end)
end)

describe("wire form", function()
  it("strips functions and keeps data local", function()
    local s = base()
    s.on_select = function() end
    s.on_action = function() end
    local n = specs.normalize(s)
    local w = specs.wire(n)
    eq("list", w.kind)
    eq(true, w.has_on_select)
    eq(true, w.has_on_action)
    eq(false, w.has_on_close)
    -- nothing in the wire form is a function, and no row carries data
    local function walk(v, path)
      ok(type(v) ~= "function" and type(v) ~= "userdata", "function at " .. path)
      if type(v) == "table" then
        for k, x in pairs(v) do
          ok(k ~= "data", "data at " .. path)
          walk(x, path .. "." .. tostring(k))
        end
      end
    end
    walk(w, "wire")
    eq(1, n.sections[1].rows[1].data.secret, "the local copy keeps data")
    ok(vim.json.encode(w), "encodes")
  end)

  it("a row's fields survive", function()
    local w = specs.wire(specs.normalize(base()))
    eq({ id = "r2", label = "two", hl = "warn", mode = "n", lhs = "<leader>x" }, w.sections[1].rows[2])
    eq({ id = "r1", label = "one", hint = "first" }, w.sections[1].rows[1])
  end)
end)

describe("patch ops", function()
  it("set_rows replaces the section in the local copy and returns the wire op", function()
    local n = specs.normalize(base())
    local op = specs.set_rows(n, "b", { { id = "n1", label = "new", data = 7 } })
    eq("sections.b.rows", op.path)
    eq({ { id = "n1", label = "new" } }, op.value)
    eq(7, n.sections[2].rows[1].data)
    eq(n.sections[2].rows[1], (specs.find_row(n, "n1")))
  end)

  it("validates like the spec does, with the path of the patch", function()
    local n = specs.normalize(base())
    local ok_, err = pcall(specs.set_rows, n, "b", { { label = "no id" } })
    eq(false, ok_)
    ok(err:find("sections.b.rows[1].id: expected non-empty string", 1, true), err)
    ok_, err = pcall(specs.set_rows, n, "b", { { id = "r1", label = "dup of a row in another section" } })
    eq(false, ok_)
    ok(err:find("duplicate row id", 1, true), err)
    ok_, err = pcall(specs.set_rows, n, "zzz", {})
    eq(false, ok_)
    ok(err:find("sections.zzz: no such section", 1, true), err)
  end)

  it("a section's own rows may reuse their ids when replaced", function()
    local n = specs.normalize(base())
    specs.set_rows(n, "a", { { id = "r1", label = "again" } })
  end)

  it("patch_ops handles title, marks and sections together, in a fixed order", function()
    local n = specs.normalize(base())
    local ops = specs.patch_ops(
      n,
      { title = "New", marks = { "r1" }, sections = { b = { rows = { { id = "q", label = "q" } } } } }
    )
    eq(
      { "title", "sections.b.rows", "marks" },
      vim.tbl_map(function(o)
        return o.path
      end, ops)
    )
    eq("New", n.title)
    ok(not pcall(specs.patch_ops, n, { bogus = 1 }))
  end)
end)

describe("estimate", function()
  it("is wider than the widest row and taller than the rows", function()
    local w, h = specs.estimate(specs.normalize(base()))
    ok(w >= 24, w)
    ok(h >= 6, h)
  end)
end)
