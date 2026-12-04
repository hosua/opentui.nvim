--- The popup.nvim form of table, tree and tabs (renderer = "popup", or no binary): the rows as a
--- list menu, sorting, expanding and switching tabs redraw it, and the callbacks get the original rows.
local ui = require "opentui.ui"
local pane = require "opentui.pane"
local fallback = require "opentui.fallback"

local function press(win, keys)
  vim.api.nvim_set_current_win(win)
  vim.api.nvim_feedkeys(vim.keycode(keys), "x", false)
end

local function text_of(win)
  return table.concat(vim.api.nvim_buf_get_lines(vim.api.nvim_win_get_buf(win), 0, -1, false), "\n")
end

local function rows()
  return {
    { id = "a", cells = { pid = 12, name = "alpha" }, sort = { pid = 12 }, data = "A" },
    { id = "b", cells = { pid = 7, name = "beta" }, sort = { pid = 7 }, data = "B" },
    { id = "c", cells = { pid = 30, name = "gamma" }, sort = { pid = 30 }, data = "C" },
  }
end

local function table_spec(extra)
  return vim.tbl_extend("force", {
    id = "fb.table",
    renderer = "popup",
    columns = { { id = "pid", title = "pid", align = "right" }, { id = "name", title = "name" } },
    rows = rows(),
  }, extra or {})
end

describe("fallback helpers", function()
  it("next_sort cycles each sortable column ascending then descending, then none", function()
    local cols = { { id = "a" }, { id = "b", sort = false }, { id = "c" } }
    local seen, cur = {}, fallback.next_sort(cols, nil)
    while cur do
      seen[#seen + 1] = cur.column .. ":" .. cur.dir
      cur = fallback.next_sort(cols, cur)
    end
    eq({ "a:asc", "a:desc", "c:asc", "c:desc" }, seen)
  end)

  it("sorted_rows orders by the sort value (numbers as numbers), stable, either way", function()
    local body = pane.normalize("table", table_spec())
    local ids = function(sort)
      return vim.tbl_map(function(r)
        return r.id
      end, fallback.sorted_rows(body, sort))
    end
    eq({ "a", "b", "c" }, ids(nil))
    eq({ "b", "a", "c" }, ids { column = "pid", dir = "asc" })
    eq({ "c", "a", "b" }, ids { column = "pid", dir = "desc" })
    eq({ "c", "b", "a" }, ids { column = "name", dir = "desc" })
  end)

  it("derive shows a table as aligned text with the header in the intro and the sort arrow", function()
    local body = pane.normalize("table", table_spec())
    local l = fallback.derive(body, { sort = { column = "pid", dir = "desc" }, open = {} })
    ok(l.intro[1]:find "pid ▾", l.intro[1])
    eq(
      { "c", "a", "b" },
      vim.tbl_map(function(r)
        return r.id
      end, l.sections[1].rows)
    )
    ok(l.sections[1].rows[1].label:find "30  gamma", l.sections[1].rows[1].label)
  end)

  it("derive flattens the open part of a tree with indent and chevrons", function()
    local body = pane.normalize("tree", {
      id = "x",
      on_expand = function() end,
      rows = {
        { id = "d", label = "d", children = { { id = "f", label = "f" } } },
        { id = "v", label = "v", lazy = true },
      },
    })
    local closed = fallback.derive(body, { open = {} }).sections[1].rows
    eq(
      { "▸ d", "▸ v" },
      vim.tbl_map(function(r)
        return r.label
      end, closed)
    )
    local open = fallback.derive(body, { open = { d = true } }).sections[1].rows
    eq(
      { "▾ d", "    f", "▸ v" },
      vim.tbl_map(function(r)
        return r.label
      end, open)
    )
  end)
end)

local function tab_table()
  local s = table_spec()
  s.id, s.renderer = nil, nil
  return s
end

describe("table, tree and tabs in popup.nvim", function()
  it("a table opens as a list menu; select calls on_select with the original row; s sorts and redraws", function()
    local picked
    local h = ui.table(table_spec {
      on_select = function(row, ctx)
        picked = { row.id, row.data, ctx.row.id }
      end,
    })
    ok(h.fallback, "the popup path")
    local win = h.fallback.win()
    local first = text_of(win)
    ok(first:find "alpha" and first:find "pid", first)
    press(h.fallback.win(), "s")
    local sorted = text_of(h.fallback.win())
    ok(sorted:find "pid ▴", sorted)
    ok(sorted:find "beta.*\n.*alpha" or sorted:find "7  beta", sorted)
    press(h.fallback.win(), "<CR>")
    eq({ "b", "B", "b" }, picked)
    h:close()
  end)

  it("a tree opens a branch with enter, and a lazy branch asks on_expand then redraws", function()
    local asked
    local selected
    local h = ui.tree {
      id = "fb.tree",
      renderer = "popup",
      on_expand = function(node, cb)
        asked = node.id
        cb { { id = "v/x", label = "x.lua" } }
      end,
      on_select = function(row)
        selected = row.id
      end,
      rows = {
        { id = "d", label = "dir", children = { { id = "d/f", label = "f.lua" } } },
        { id = "v", label = "vendor", lazy = true },
      },
    }
    local win = h.fallback.win()
    ok(not text_of(win):find "f.lua")
    press(win, "<CR>")
    ok(text_of(h.fallback.win()):find "f.lua")
    press(h.fallback.win(), "G")
    press(h.fallback.win(), "<CR>")
    eq("v", asked)
    ok(text_of(h.fallback.win()):find "x.lua")
    press(h.fallback.win(), "G")
    press(h.fallback.win(), "<CR>")
    eq("v/x", selected)
    h:close()
  end)

  it("tabs show the active tab and 2, ] switch it; on_tab hears it; the title carries the strip", function()
    local heard = {}
    local h = ui.tabs {
      id = "fb.tabs",
      renderer = "popup",
      on_tab = function(id)
        heard[#heard + 1] = id
      end,
      tabs = {
        {
          id = "s",
          title = "Sessions",
          spec = { sections = { { id = "x", title = "X", rows = { { id = "r", label = "session row" } } } } },
        },
        { id = "p", title = "Processes", spec = tab_table() },
      },
    }
    ok(text_of(h.fallback.win()):find "session row")
    press(h.fallback.win(), "2")
    ok(text_of(h.fallback.win()):find "alpha")
    press(h.fallback.win(), "]")
    ok(text_of(h.fallback.win()):find "session row")
    eq({ "p", "s" }, heard)
    h:close()
  end)

  it("a patch redraws; closing runs on_close once", function()
    local closed = {}
    local h = ui.table(table_spec {
      on_close = function(r)
        closed[#closed + 1] = r
      end,
    })
    h:set_rows { { id = "z", cells = { pid = 1, name = "zed" } } }
    ok(text_of(h.fallback.win()):find "zed")
    h:close()
    h:close()
    eq({ "quit" }, closed)
    eq(false, h:is_open())
  end)
end)
