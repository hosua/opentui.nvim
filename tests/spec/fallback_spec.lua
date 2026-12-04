--- Fallback parity: every spec the TUI frame tests use is also rendered through popup.list_menu.
--- The assertion is on content, not layout: the same sections, rows and order, and the same plugin
--- keys in the legend.
local specs = require "opentui.spec"
local fallback = require "opentui.fallback"
local list_menu = require "popup.list_menu"
local ui = require "opentui.ui"
local root = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h:h:h")

--- A TS fixture (JSON) as the Lua spec a plugin would have written.
local function fixture(name)
  local fh = assert(io.open(root .. "/ts/test/fixtures/" .. name, "r"))
  local data = vim.json.decode(fh:read "*a")
  fh:close()
  data.kind = nil
  return data
end

local function strip_markup(line)
  return vim.trim(line)
end

local FIXTURES = { "list_demo.json" }

describe("fallback parity", function()
  for _, name in ipairs(FIXTURES) do
    it(name .. ": the popup menu has the same sections, rows and order", function()
      local norm = specs.normalize(fixture(name))
      local menu = fallback.menu_spec(norm, function() end, function() end)
      eq(#norm.sections, #menu.groups)
      local lines = list_menu.build(menu)
      local pos = 0
      local function find_after(text)
        for i = pos + 1, #lines do
          if lines[i]:find(text, 1, true) then
            pos = i
            return i
          end
        end
        error(("%q is not in the popup menu after line %d:\n%s"):format(text, pos, table.concat(lines, "\n")))
      end
      for _, line in ipairs(norm.intro or {}) do
        find_after(line)
      end
      for i, s in ipairs(norm.sections) do
        eq(s.title, menu.groups[i].title)
        find_after(s.title)
        eq(s.rows == "loading" and 1 or #s.rows, #menu.groups[i].items)
        if s.rows ~= "loading" then
          for j, r in ipairs(s.rows) do
            eq(r.id, menu.groups[i].items[j].id)
            eq(r.label, menu.groups[i].items[j].label)
            find_after(r.label)
            if r.hint then
              ok(lines[pos]:find(r.hint, 1, true), "hint of " .. r.id)
            end
          end
        end
      end
    end)

    it(
      name .. ": the plugin's keys are in the popup legend with their descriptions, and fire the same actions",
      function()
        local norm = specs.normalize(fixture(name))
        local got = {}
        norm.on_action = function(action, ctx)
          got[#got + 1] = { action, ctx.row and ctx.row.id }
        end
        local menu = fallback.menu_spec(norm, function(item)
          return { row = item }
        end, function() end)
        eq(#norm.keys, #menu.keys)
        local footer = list_menu.border_footer(menu)
        local text = table.concat(vim.tbl_map(function(c)
          return c[1]
        end, footer))
        for i, k in ipairs(norm.keys) do
          ok(text:find(k.desc, 1, true), ("legend lacks %q: %s"):format(k.desc, text))
          eq(k.key, menu.keys[i].key)
          -- a danger key asks first (pane.confirm_then); the stub answers yes at once
          local pane = require "opentui.pane"
          local asked, saved = {}, pane.confirm_then
          pane.confirm_then = function(_, key, _, run)
            asked[#asked + 1] = key.action
            run()
          end
          menu.keys[i].fn { id = "wt" }
          pane.confirm_then = saved
          eq(k.danger and { k.action } or {}, asked, k.action)
          eq({ k.action, "wt" }, got[#got])
        end
        ok(text:find("select", 1, true), "the standard select entry")
      end
    )
  end

  it("a loading section shows one disabled loading line", function()
    local s = fixture "list_demo.json"
    s.sections[2].rows = "loading"
    local menu = fallback.menu_spec(specs.normalize(s), function() end, function() end)
    eq("Loading…", menu.groups[2].items[1].label)
  end)

  it("hl tokens map to the popup levels", function()
    local norm = specs.normalize(fixture "list_demo.json")
    local menu = fallback.menu_spec(norm, function() end, function() end)
    local levels = {}
    for _, it_ in ipairs(menu.groups[3].items) do
      levels[it_.id] = it_.level
    end
    eq({ m1 = "error", m2 = "warn", m3 = "ok", m4 = "info" }, levels)
  end)
end)

describe("renderer = popup, end to end", function()
  local function press(win, keys)
    vim.api.nvim_set_current_win(win)
    vim.api.nvim_feedkeys(vim.keycode(keys), "x", false)
  end

  it("opens the same spec in popup.list_menu: select, a plugin key, close", function()
    local wins = #vim.api.nvim_list_wins()
    local events, closed = {}, nil
    local h = ui.list {
      id = "fallback.e2e",
      title = "Fallback",
      renderer = "popup",
      sections = {
        {
          id = "a",
          title = "A",
          rows = { { id = "r1", label = "one", data = "d1" }, { id = "r2", label = "two", data = "d2" } },
        },
      },
      keys = { { key = "t", desc = "tag", action = "tag" } },
      on_select = function(row, ctx)
        events[#events + 1] = { "select", row.id, row.data, ctx.section.id }
      end,
      on_action = function(action, ctx)
        events[#events + 1] = { action, ctx.row.id }
      end,
      on_close = function(reason)
        closed = reason
      end,
    }
    ok(h:is_open())
    eq(wins + 1, #vim.api.nvim_list_wins())
    local win = h.fallback.win()
    press(win, "j")
    press(win, "<CR>")
    press(win, "t")
    eq({ { "select", "r2", "d2", "a" }, { "tag", "r2" } }, events)
    press(win, "q")
    eq("quit", closed)
    eq(false, h:is_open())
    eq(wins, #vim.api.nvim_list_wins())
    eq(nil, ui.open_lists["fallback.e2e"])
  end)

  it("h:close() and h:set_rows() work without the binary", function()
    local h = ui.list {
      id = "fallback.update",
      renderer = "popup",
      sections = { { id = "a", title = "A", rows = { { id = "r1", label = "one" } } } },
    }
    h:set_rows("a", { { id = "r9", label = "nine" }, { id = "r1", label = "one" } })
    local buf = vim.api.nvim_win_get_buf(h.fallback.win())
    local text = table.concat(vim.api.nvim_buf_get_lines(buf, 0, -1, false), "\n")
    ok(text:find("nine", 1, true), text)
    h:close()
    eq(false, h:is_open())
  end)

  it("a missing binary and no way to build it falls back to the popup with a notice", function()
    local choice, why = ui.choose({ renderer = "auto" }, { bin_ok = false, can_build = false, popup_ok = true })
    eq("popup", choice)
    ok(why:find "cannot be built", why)
    eq("build", (ui.choose({ renderer = "auto" }, { bin_ok = false, can_build = true, popup_ok = true })))
    eq("opentui", (ui.choose({ renderer = "auto" }, { bin_ok = true, can_build = false, popup_ok = true })))
    eq("popup", (ui.choose({ renderer = "popup" }, { bin_ok = true, can_build = true, popup_ok = true })))
  end)
end)
