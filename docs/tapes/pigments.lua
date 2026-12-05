-- Fixture for the wave-E tapes. No file access or callbacks outside the demo.
local ui = require "opentui.ui"
local rows = {
  { id = "mint", label = "Mint green" },
  { id = "teal", label = "Teal green" },
  { id = "blue", label = "Prussian blue" },
}
local tab = { id = "catalog", title = "Catalog", spec = { rows = rows } }
local entry = vim.env.OPENTUI_ROOT .. "/tests/live/fixtures/review_app.tsx"
vim.api.nvim_create_user_command("PigmentPage", function(o)
  ui.app { id = "page", title = "Field notes", entry = entry, args = { widget = o.args }, width = 136 }
end, { nargs = 1 })
vim.api.nvim_create_user_command("PigmentList", function()
  ui.list {
    id = "pigments",
    title = "Pigments",
    multi = true,
    search = "filter",
    start = "mint",
    width = 115,
    height = 12,
    sections = { { id = "s", title = "Inventory", hide_count = true, rows = rows } },
    keys = { { key = "D", action = "remove", desc = "remove", danger = true } },
    on_action = function() end,
  }
end, {})
vim.api.nvim_create_user_command("PigmentTable", function()
  ui.table {
    id = "catalog",
    title = "Pigment catalog",
    width = 126,
    height = 14,
    intro = { "Catalog by colour family" },
    columns = { { id = "name", title = "Name", fill = true }, { id = "finish", title = "Finish" } },
    rows = {
      {
        id = "c",
        cells = { name = "Copper" },
        expanded = true,
        children = {
          { id = "v", cells = { name = "Verdigris", finish = "Matte" }, cell_hl = { finish = "ok" } },
        },
      },
      { id = "i", cells = { name = "Iron", finish = "Gloss" }, cell_hl = { finish = "warn" } },
    },
    preview = {
      position = "right",
      body_first = true,
      on_preview = function(r, cb)
        if r.id == "v" then
          cb { styled = { { { "Patina", "ok" }, { " on copper" } } } }
        else
          cb { markdown = "# " .. r.cells.name .. "\n\n**Mineral pigment**" }
        end
      end,
    },
  }
end, {})
vim.api.nvim_create_user_command("PigmentTabs", function()
  local h = ui.tabs { id = "atlas", title = "Field atlas", tabs = { tab } }
  vim.defer_fn(function()
    if h:is_open() then
      h:add_tab {
        id = "detail",
        title = "Detail",
        select = true,
        spec = { rows = { { id = "s", label = "New sample" } } },
      }
    end
  end, 1500)
end, {})
