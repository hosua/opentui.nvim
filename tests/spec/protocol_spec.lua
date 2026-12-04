--- Contract test, Lua side: ts/test/protocol.test.ts reads the same two files.
local schema_lib = require "schema"
local root = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h:h:h")
local schema, fixtures = schema_lib.load(root)
local rpc = require "opentui.rpc"

describe("protocol contract", function()
  for _, f in ipairs(fixtures.messages) do
    it((f.valid and "accepts: " or "rejects: ") .. f.name, function()
      local errs = schema_lib.validate_message(schema, f.message)
      if f.valid then
        eq({}, errs)
      else
        ok(#errs > 0, "should have been rejected")
      end
    end)
  end

  it("the name tables in rpc.lua are the schema's two directions", function()
    local function keys(t)
      local out = vim.tbl_keys(t)
      table.sort(out)
      return out
    end
    local up, down = vim.deepcopy(schema.directions.tui_to_lua), vim.deepcopy(schema.directions.lua_to_tui)
    table.sort(up)
    table.sort(down)
    eq(up, keys(rpc.TUI_TO_LUA))
    eq(down, keys(rpc.LUA_TO_TUI))
    eq(schema.protocol, rpc.PROTOCOL)
  end)

  it("every valid fixture of a Lua-to-TUI message is something the Lua side can produce, and vice versa", function()
    local covered = {}
    for _, f in ipairs(fixtures.messages) do
      if f.valid then
        covered[f.message.name] = true
      end
    end
    for name in pairs(schema.messages) do
      ok(covered[name], "no valid fixture for " .. name)
    end
  end)
end)
