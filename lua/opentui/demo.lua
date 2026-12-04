--- `:OpenTUI demo [confirm|input|form]`: a window that shows what a Lua-declared window does (a list
--- by default). Selections, actions, answers and changes come back through vim.notify from the
--- callbacks, so you can see the round trip.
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

local function say_fn(opts)
  return (opts or {}).say or function(msg)
    vim.notify("opentui demo: " .. msg, vim.log.levels.INFO)
  end
end

--- A danger confirm: the title in the danger colour, the destructive choice not the default.
--- @param opts { renderer: string|nil, say: fun(msg: string)|nil }|nil
--- @return table
function M.confirm_spec(opts)
  opts = opts or {}
  local say = say_fn(opts)
  return {
    id = "opentui.demo.confirm",
    title = "Discard changes",
    renderer = opts.renderer or "auto",
    danger = true,
    lines = { "lua/mappings.lua", "lua/plugins/init.lua", "This cannot be undone." },
    choices = { { key = "y", label = "discard" }, { key = "n", label = "keep", default = true } },
    on_choice = function(key)
      say("choice " .. tostring(key))
    end,
    on_close = function(reason)
      say("closed (" .. reason .. ")")
    end,
  }
end

local BRANCHES = { "feature/alpha", "feature/beta", "fix/gamma", "main" }

--- One line with validation (no spaces, not empty) and completion over a few branch names.
--- @param opts { renderer: string|nil, say: fun(msg: string)|nil }|nil
--- @return table
function M.input_spec(opts)
  opts = opts or {}
  local say = say_fn(opts)
  return {
    id = "opentui.demo.input",
    title = "New branch",
    renderer = opts.renderer or "auto",
    prompt = "Branch name (no spaces; tab completes)",
    default = "feature/",
    validate = function(text)
      if text == "" then
        return "the name is empty"
      elseif text:find "%s" then
        return "no spaces in a branch name"
      end
    end,
    complete = function(text)
      return vim.tbl_filter(function(b)
        return vim.startswith(b, text)
      end, BRANCHES)
    end,
    on_submit = function(text)
      say(text and ("submitted " .. text) or "input cancelled")
    end,
    on_close = function(reason)
      say("closed (" .. reason .. ")")
    end,
  }
end

--- A text, a toggle, a choice and a number field.
--- @param opts { renderer: string|nil, say: fun(msg: string)|nil }|nil
--- @return table
function M.form_spec(opts)
  opts = opts or {}
  local say = say_fn(opts)
  return {
    id = "opentui.demo.form",
    title = "Settings",
    renderer = opts.renderer or "auto",
    fields = {
      { id = "name", label = "Name", type = "text", value = "opentui" },
      { id = "auto", label = "Autosave", type = "toggle", value = true },
      {
        id = "mode",
        label = "Mode",
        type = "choice",
        choices = { "fast", "safe", "paranoid" },
        value = "safe",
        hint = "how careful",
      },
      { id = "retries", label = "Retries", type = "number", value = 3, min = 0, max = 10 },
    },
    on_change = function(id, value)
      say(("changed %s = %s"):format(id, tostring(value)))
    end,
    on_submit = function(values)
      say(
        ("submitted name=%s auto=%s mode=%s retries=%s"):format(values.name, values.auto, values.mode, values.retries)
      )
    end,
    on_close = function(reason)
      say("closed (" .. reason .. ")")
    end,
  }
end

M.KINDS = { "confirm", "input", "form" }

--- Open the demo: `:OpenTUI demo [confirm|input|form] [popup]`. `popup` forces the popup.nvim
--- fallback.
--- @param args string[]
--- @return table handle
function M.open(args)
  local kind, renderer = "list", "auto"
  for _, a in ipairs(args or {}) do
    if a == "popup" then
      renderer = "popup"
    elseif vim.tbl_contains(M.KINDS, a) then
      kind = a
    end
  end
  local ui = require "opentui.ui"
  if kind == "confirm" then
    return ui.confirm(M.confirm_spec { renderer = renderer })
  elseif kind == "input" then
    return ui.input(M.input_spec { renderer = renderer })
  elseif kind == "form" then
    return ui.form(M.form_spec { renderer = renderer })
  end
  return ui.list(M.spec { renderer = renderer })
end

return M
