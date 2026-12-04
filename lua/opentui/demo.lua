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

local MB = { 912, 488, 402, 96, 1900 }

--- Sample processes, as table rows.
local function process_rows(shuffle)
  local names = { "default", "tui-apps", "pokemon-unbound", "(no session)", "scratch" }
  local ups = { "6h 12m", "2d 3h", "1d 1h", "14m", "3m" }
  local up_seconds = { 22320, 183600, 90000, 840, 180 }
  local rows = {}
  for i = 1, 5 do
    local mb = MB[i] + (shuffle and (i * 37) % 90 or 0)
    rows[i] = {
      id = "p" .. (48000 + i * 1111),
      cells = {
        pid = 48000 + i * 1111,
        session = names[i],
        mem = mb >= 1000 and ("%.1f GB"):format(mb / 1000) or (mb .. " MB"),
        up = ups[i],
      },
      sort = { mem = mb, up = up_seconds[i] },
      hl = i == 5 and "danger" or i == 4 and "warn" or nil,
    }
  end
  return rows
end

local PROCESS_COLUMNS = {
  { id = "pid", title = "pid", align = "right" },
  { id = "session", title = "session" },
  { id = "mem", title = "memory", align = "right" },
  { id = "up", title = "uptime" },
}

--- A table: sort with `s`, mark with space, `x` is a danger key.
--- @param opts { renderer: string|nil, say: fun(msg: string)|nil }|nil
--- @return table
function M.table_spec(opts)
  opts = opts or {}
  local say = say_fn(opts)
  return {
    id = "opentui.demo.table",
    title = "Processes",
    renderer = opts.renderer or "auto",
    columns = PROCESS_COLUMNS,
    rows = process_rows(),
    sort = { column = "mem", dir = "desc" },
    multi = true,
    search = true,
    keys = { { key = "x", desc = "kill", action = "kill", priority = 3, danger = true } },
    on_select = function(row)
      say("selected pid " .. row.id:sub(2))
    end,
    on_action = function(action, ctx)
      say(("%s %s (marked: %d)"):format(action, ctx.row and ctx.row.id or "nothing", #ctx.marked))
    end,
    on_close = function(reason)
      say("closed (" .. reason .. ")")
    end,
  }
end

--- A tree of the plugin's own directory; a directory is listed when first opened (0.4 s later, so
--- the loading row can be seen).
--- @param opts { renderer: string|nil, say: fun(msg: string)|nil, root: string|nil }|nil
--- @return table
function M.tree_spec(opts)
  opts = opts or {}
  local say = say_fn(opts)
  local root = opts.root or vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h:h:h")
  local function list(dir)
    local out = {}
    for name, kind in vim.fs.dir(dir) do
      if not name:match "^%." and name ~= "node_modules" and name ~= "build" then
        local path = dir .. "/" .. name
        out[#out + 1] = {
          id = path,
          label = name,
          lazy = kind == "directory" or nil,
          hl = kind == "directory" and "info" or nil,
          data = { path = path, dir = kind == "directory" },
        }
      end
    end
    table.sort(out, function(a, b)
      if a.data.dir ~= b.data.dir then
        return a.data.dir
      end
      return a.label < b.label
    end)
    return out
  end
  return {
    id = "opentui.demo.tree",
    title = vim.fn.fnamemodify(root, ":t"),
    renderer = opts.renderer or "auto",
    rows = list(root),
    search = true,
    on_expand = function(node, cb)
      vim.defer_fn(function()
        cb(list(node.data.path))
      end, opts.delay or 400)
    end,
    on_select = function(row)
      say("selected " .. vim.fn.fnamemodify(row.data.path, ":~"))
    end,
    on_close = function(reason)
      say("closed (" .. reason .. ")")
    end,
  }
end

local SAMPLE_DIFF = table.concat({
  "diff --git a/lua/opentui/ui.lua b/lua/opentui/ui.lua",
  "--- a/lua/opentui/ui.lua",
  "+++ b/lua/opentui/ui.lua",
  "@@ -12,7 +12,9 @@ local M = {}",
  ' local specs = require "opentui.spec"',
  "-local old = true",
  '+local pane = require "opentui.pane"',
  "+local added = 1",
  " ",
}, "\n")

--- A list of files with a pane that shows the one under the cursor: a file (coloured), a diff, text, an error.
--- @param opts { renderer: string|nil, say: fun(msg: string)|nil, root: string|nil }|nil
--- @return table
function M.preview_spec(opts)
  opts = opts or {}
  local say = say_fn(opts)
  local root = opts.root or vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h:h:h")
  return {
    id = "opentui.demo.preview",
    title = "Preview",
    -- tall enough for the whole sample diff, wide enough for the list and the pane
    width = 100,
    height = 16,
    renderer = opts.renderer or "auto",
    search = true,
    rows = {
      { id = "ui", label = "ui.lua", hint = "lua file", data = { file = root .. "/lua/opentui/ui.lua" } },
      { id = "readme", label = "README.md", hint = "text file", data = { file = root .. "/README.md" } },
      { id = "diff", label = "pending changes", hint = "a diff", hl = "warn", data = { diff = SAMPLE_DIFF } },
      {
        id = "text",
        label = "notes",
        hint = "plain lines",
        data = { lines = { "first line", "second line", "", "last line" } },
      },
      {
        id = "missing",
        label = "gone.lua",
        hint = "a file that is not there",
        hl = "danger",
        data = { file = root .. "/gone.lua" },
      },
    },
    on_preview = function(row, cb)
      -- a little delay, as a real source (git, a language server) has
      vim.defer_fn(function()
        cb(row.data)
      end, 150)
    end,
    on_select = function(row)
      say("selected " .. row.label)
    end,
    on_close = function(reason)
      say("closed (" .. reason .. ")")
    end,
  }
end

--- Tabs: a list, a table refreshed with `r` (the busy line while it works) and a tree with a pane below.
--- @param opts { renderer: string|nil, say: fun(msg: string)|nil, ref: { handle: table|nil }|nil }|nil
--- @return table
function M.tabs_spec(opts)
  opts = opts or {}
  local say = say_fn(opts)
  local procs = M.table_spec(opts)
  local files = M.tree_spec(opts)
  files.id, files.title = "cleanup", nil
  files.preview = {
    position = "bottom",
    on_preview = function(row, cb)
      if row.data.dir then
        return cb { lines = { row.data.path, "", "a directory" } }
      end
      cb { file = row.data.path }
    end,
  }
  procs.id, procs.title, procs.renderer, procs.on_close = "processes", nil, nil, nil
  files.renderer, files.on_close = nil, nil
  procs.keys[#procs.keys + 1] = { key = "r", desc = "refresh", action = "refresh", priority = 2 }
  local shuffled = false
  local ref = opts.ref or {}
  local inner = procs.on_action
  procs.on_action = function(action, ctx)
    if action ~= "refresh" then
      return inner(action, ctx)
    end
    local h = ref.handle
    h:busy "Refreshing processes…"
    vim.defer_fn(function()
      shuffled = not shuffled
      h:set_rows("processes", process_rows(shuffled))
      h:idle()
    end, opts.delay or 1200)
  end
  return {
    id = "opentui.demo.tabs",
    title = "Session manager",
    renderer = opts.renderer or "auto",
    on_tab = function(id)
      say("tab " .. id)
    end,
    tabs = {
      {
        id = "sessions",
        title = "Sessions",
        spec = {
          search = true,
          sections = {
            {
              id = "here",
              title = "This project",
              rows = {
                { id = "default", label = "default", hint = "main 14 buffers saved 4m ago", hl = "ok" },
                { id = "rewrite", label = "opentui-rewrite", hint = "6 buffers saved 2h ago" },
              },
            },
            {
              id = "all",
              title = "All projects",
              rows = { { id = "poke", label = "pokemon-unbound", hint = "saved 1d ago" } },
            },
          },
          on_select = function(row)
            say("load session " .. row.label)
          end,
        },
      },
      { id = "processes", title = "Processes", spec = procs },
      { id = "cleanup", title = "Cleanup", spec = files },
    },
    on_close = function(reason)
      say("closed (" .. reason .. ")")
    end,
  }
end

--- Where the example app lives (ts/examples/hello-app/app.tsx next to this plugin's lua/ dir).
M.APP_ENTRY = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h:h:h") .. "/ts/examples/hello-app/app.tsx"

--- The demo app: a ui.app whose handler `greet` answers and then sends the app a `ping` event, so
--- one key press shows both directions of the channel.
--- @param opts { say: fun(msg: string)|nil, entry: string|nil }|nil
--- @return table spec
function M.app_spec(opts)
  opts = opts or {}
  local say = say_fn(opts)
  local greeted = 0
  return {
    id = "opentui.demo.app",
    title = "Hello app",
    entry = opts.entry or M.APP_ENTRY,
    args = { greeting = "Hello from Lua" },
    handlers = {
      greet = function(p, ctx)
        greeted = greeted + 1
        say(("greet #%d from %s"):format(greeted, p and p.from or "?"))
        local n = greeted
        vim.defer_fn(function()
          if ctx.handle:is_open() then
            ctx.handle:emit("ping", { n = n })
          end
        end, 30)
        return { hello = "from Lua", n = greeted }
      end,
    },
    on_close = function(reason)
      say("closed (" .. tostring(reason) .. ")")
    end,
  }
end

M.KINDS = { "confirm", "input", "form", "tabs", "table", "tree", "preview", "app" }

--- Open the demo: `:OpenTUI demo [confirm|input|form|tabs|table|tree|preview] [popup]`. `popup` forces the popup.nvim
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
  if kind == "app" then
    return ui.app(M.app_spec())
  elseif kind == "confirm" then
    return ui.confirm(M.confirm_spec { renderer = renderer })
  elseif kind == "input" then
    return ui.input(M.input_spec { renderer = renderer })
  elseif kind == "form" then
    return ui.form(M.form_spec { renderer = renderer })
  elseif kind == "table" then
    return ui.table(M.table_spec { renderer = renderer })
  elseif kind == "tree" then
    return ui.tree(M.tree_spec { renderer = renderer })
  elseif kind == "preview" then
    return ui.preview(M.preview_spec { renderer = renderer })
  elseif kind == "tabs" then
    local ref = {}
    ref.handle = ui.tabs(M.tabs_spec { renderer = renderer, ref = ref })
    return ref.handle
  end
  return ui.list(M.spec { renderer = renderer })
end

return M
