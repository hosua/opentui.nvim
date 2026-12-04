--- `:OpenTUI demo`: a list window that shows what a Lua-declared window does. Selections, actions
--- and marks come back through vim.notify from the callbacks, so you can see the round trip.
local M = {}

--- The demo spec. Pure: no window opens.
--- @param opts { renderer: string|nil, say: fun(msg: string)|nil }|nil
--- @return table
function M.spec(opts)
  opts = opts or {}
  local say = opts.say or function(msg)
    vim.notify("opentui demo: " .. msg, vim.log.levels.INFO)
  end
  local function marks(ctx)
    return #ctx.marked == 0 and "none marked" or ("marked: " .. table.concat(ctx.marked, ", "))
  end
  return {
    id = "opentui.demo",
    title = "OpenTUI demo",
    renderer = opts.renderer or "auto",
    multi = true,
    search = true,
    columns = "auto",
    intro = {
      "Declared in Lua: this table is the whole window.",
      "j/k move, enter selects, space marks, / searches, q closes.",
      "Callbacks run in Neovim and report through vim.notify.",
    },
    sections = {
      {
        id = "targets",
        title = "Targets",
        rows = {
          { id = "wt", label = "working tree", hint = "3 files changed", data = { kind = "wt" } },
          { id = "trunk", label = "origin/main", hint = "2 ahead, 1 behind", hl = "warn" },
          { id = "branch", label = "another branch…" },
        },
      },
      {
        id = "keymaps",
        title = "Keymaps",
        rows = {
          { id = "gd", mode = "n", lhs = "<leader>gd", label = "diff against a target", hint = "git-gud" },
          { id = "gp", mode = "n,x", lhs = "<leader>gp", label = "preview the hunk" },
          { id = "kk", mode = "n", lhs = "<leader>km", label = "keymap list", hint = "keymap-helper" },
        },
      },
      {
        id = "meaning",
        title = "Meaning colours",
        rows = {
          { id = "danger", label = "danger", hint = "deletes, discards", hl = "danger" },
          { id = "warn", label = "warning", hint = "conflicts, diverged", hl = "warn" },
          { id = "ok", label = "success", hint = "staged, pushed", hl = "ok" },
          { id = "info", label = "notice", hint = "fetched, unchanged", hl = "info" },
        },
      },
      {
        id = "archive",
        title = "Archived (collapsed)",
        collapsed = true,
        rows = { { id = "old1", label = "old thing" }, { id = "old2", label = "older thing" } },
      },
    },
    keys = {
      { key = "t", desc = "tag", action = "tag", priority = 2 },
      { key = "D", desc = "discard", action = "discard", priority = 3, danger = true },
    },
    on_select = function(row, ctx)
      say(("selected %s (%s); %s"):format(row.label, row.id, marks(ctx)))
    end,
    on_action = function(action, ctx)
      say(("action %q on %s; %s"):format(action, ctx.row and ctx.row.id or "no row", marks(ctx)))
    end,
    on_close = function(reason)
      say("closed (" .. reason .. ")")
    end,
  }
end

--- Open the demo. `popup` forces the popup.list_menu fallback.
--- @param args string[]
--- @return table handle
function M.open(args)
  local renderer = args and args[1] == "popup" and "popup" or "auto"
  return require("opentui.ui").list(M.spec { renderer = renderer })
end

return M
