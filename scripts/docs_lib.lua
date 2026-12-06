--- The API docs under docs/api: parse a page, check its shape, run its examples and write the
--- `output` blocks, build index.json. Used by scripts/gen_docs.lua (`make docs`, `make docs-check`)
--- and by the specs. Nothing here is loaded by the plugin itself.
---
--- Page shape (design/docs/12-docs-format.md):
---
---   # name
---   <!-- type: function -->
---   summary paragraph
---   ## Fields     (a bullet list)
---   ## Examples   (>= 2: a lua or tsx block marked `frame` or `value`, then its `output` block)
---   ## Errors
---   ## Feature flag
---
--- An example block's info string: `lua frame size=44x10 keys=j,j`, `lua value`, `tsx frame size=50x8`.
---   - `lua frame`: the code opens a window; the real host draws it (host --spec --script) and the
---     frame is the output. `keys=` are driver steps (`j`, `C-d`, `return`, `wait`, `resize:60x20`,
---     `emit:name` or `emit:name={"a":1}`: what `h:emit` sends).
---   - `lua value`: the code returns a value; the output is that value printed.
---   - `lua value popup`: as `value`, with the real renderer choice, so `renderer = "popup"` opens the fallback.
---   - `tsx frame`: an app entry run by `opentui-nvim app --script`.
local M = {}

M.SECTIONS = { "Fields", "Examples", "Errors", "Feature flag" }
M.TYPES = { "function", "handle", "config", "concept", "command", "library" }

local function parse_attrs(rest)
  local attrs = {}
  for tok in rest:gmatch "%S+" do
    local k, v = tok:match "^([%w_-]+)=(.*)$"
    if k then
      attrs[k] = v
    else
      attrs[tok] = true
    end
  end
  return attrs
end

--- Split a page into text and example items. Other fenced blocks stay inside the text.
--- @param text string
--- @return table[] items { type = "text", lines } | { type = "example", lang, info, attrs, code, output|nil }
function M.parse(text)
  local lines = vim.split(text, "\n", { plain = true })
  local items, buf = {}, {}
  local function flush()
    if #buf > 0 then
      items[#items + 1] = { type = "text", lines = buf }
      buf = {}
    end
  end
  local i = 1
  while i <= #lines do
    local info = lines[i]:match "^```(.*)$"
    if not info then
      buf[#buf + 1] = lines[i]
      i = i + 1
    else
      local j = i + 1
      while j <= #lines and lines[j] ~= "```" do
        j = j + 1
      end
      local lang, rest = info:match "^(%S*)%s*(.*)$"
      local attrs = parse_attrs(rest)
      if (lang == "lua" or lang == "tsx") and (attrs.frame or attrs.value) then
        flush()
        local ex = {
          type = "example",
          lang = lang,
          info = info,
          attrs = attrs,
          code = table.concat(lines, "\n", i + 1, j - 1),
        }
        local k = j + 1
        if lines[k] == "" then
          k = k + 1
        end
        if lines[k] == "```output" then
          local m = k + 1
          while m <= #lines and lines[m] ~= "```" do
            m = m + 1
          end
          ex.output = table.concat(lines, "\n", k + 1, m - 1)
          i = m + 1
        else
          i = j + 1
        end
        items[#items + 1] = ex
      else
        for n = i, math.min(j, #lines) do
          buf[#buf + 1] = lines[n]
        end
        i = j + 1
      end
    end
  end
  flush()
  return items
end

--- The page text for items (the inverse of parse, with each example's output in place).
--- @param items table[]
--- @return string
function M.render(items)
  local out = {}
  for _, it in ipairs(items) do
    if it.type == "text" then
      vim.list_extend(out, it.lines)
    else
      out[#out + 1] = "```" .. it.info
      vim.list_extend(out, vim.split(it.code, "\n", { plain = true }))
      out[#out + 1] = "```"
      if it.output ~= nil then
        out[#out + 1] = ""
        out[#out + 1] = "```output"
        vim.list_extend(out, vim.split(it.output, "\n", { plain = true }))
        out[#out + 1] = "```"
      end
    end
  end
  return table.concat(out, "\n")
end

--- @param items table[]
--- @return table[] examples
function M.examples(items)
  return vim.tbl_filter(function(it)
    return it.type == "example"
  end, items)
end

local function read(path)
  local f = assert(io.open(path, "rb"))
  local s = f:read "*a"
  f:close()
  return s
end

local function write(path, text)
  local f = assert(io.open(path, "wb"))
  f:write(text)
  f:close()
end

M.read, M.write = read, write

--- The name (H1) and type of a page; nil, why when the header is wrong.
--- @param text string
--- @return table|nil header { name, type }
--- @return string|nil why
function M.header(text)
  local lines = vim.split(text, "\n", { plain = true })
  local name = (lines[1] or ""):match "^# (.+)$"
  if not name then
    return nil, "line 1 must be `# <name>`"
  end
  local ty = (lines[2] or ""):match "^<!%-%- type: (%S+) %-%->$"
  if not ty then
    return nil, "line 2 must be `<!-- type: <type> -->`"
  end
  if not vim.tbl_contains(M.TYPES, ty) then
    return nil, ("type %q is not one of %s"):format(ty, table.concat(M.TYPES, ", "))
  end
  return { name = name, type = ty }
end

--- Structure problems of one page: sections, summary, bullets, examples with outputs.
--- @param text string
--- @return string[] problems
function M.check_shape(text)
  local problems = {}
  local _, why = M.header(text)
  if why then
    problems[#problems + 1] = why
  end
  local lines = vim.split(text, "\n", { plain = true })
  local heads = {}
  local infence = false
  for n, l in ipairs(lines) do
    if l:match "^```" then
      infence = not infence
    elseif not infence then
      local h = l:match "^## (.+)$"
      if h then
        heads[#heads + 1] = { name = h, line = n }
      end
    end
  end
  local names = vim.tbl_map(function(h)
    return h.name
  end, heads)
  if not vim.deep_equal(names, M.SECTIONS) then
    problems[#problems + 1] = ("sections must be %s in this order, found %s"):format(
      table.concat(M.SECTIONS, ", "),
      table.concat(names, ", ")
    )
    return problems
  end
  -- summary: text between line 3 and the first section
  local summary = vim.trim(table.concat(lines, "\n", 3, heads[1].line - 1))
  if summary == "" then
    problems[#problems + 1] = "no summary between the header and `## Fields`"
  end
  -- fields: bullets, no prose
  local function body(i)
    local last = heads[i + 1] and heads[i + 1].line - 1 or #lines
    return vim.trim(table.concat(lines, "\n", heads[i].line + 1, last)), heads[i].line + 1, last
  end
  local fields = body(1)
  if not fields:match "^%- " then
    problems[#problems + 1] = "`## Fields` must start with a bullet list"
  end
  for _, i in ipairs { 1, 3, 4 } do
    local b, from, to = body(i)
    if b == "" then
      problems[#problems + 1] = ("`## %s` is empty"):format(M.SECTIONS[i])
    end
    -- every list is a bullet list: no numbered items
    for n = from, to do
      if lines[n]:match "^%d+%. " then
        problems[#problems + 1] = ("line %d: use a bullet, not a numbered list"):format(n)
      end
    end
  end
  -- examples
  local exb = table.concat(lines, "\n", heads[2].line + 1, heads[3].line - 1)
  local items = M.parse(exb)
  local ex = M.examples(items)
  if #ex < 2 then
    problems[#problems + 1] = ("`## Examples` needs at least 2 examples, found %d"):format(#ex)
  end
  for n, e in ipairs(ex) do
    if e.output == nil or vim.trim(e.output) == "" then
      problems[#problems + 1] = ("example %d has no output block"):format(n)
    end
  end
  -- no example outside Examples
  for _, i in ipairs { 1, 3, 4 } do
    local b = body(i)
    if #M.examples(M.parse(b)) > 0 then
      problems[#problems + 1] = ("`## %s` holds an example; examples go under `## Examples`"):format(M.SECTIONS[i])
    end
  end
  return problems
end

--- The pages of a directory: sorted file names (without the dir), index.json excluded.
--- @param dir string
--- @return string[]
function M.pages(dir)
  local out = {}
  for _, f in ipairs(vim.fn.globpath(dir, "*.md", false, true)) do
    out[#out + 1] = vim.fn.fnamemodify(f, ":t")
  end
  table.sort(out)
  return out
end

--- index.json text for the pages in `dir`: entries { name, path, type } sorted by name, and the
--- DevDocs `types` list. Deterministic, written by hand so key order never moves.
--- @param dir string
--- @return string text
--- @return string[] problems
function M.index(dir)
  local entries, problems = {}, {}
  for _, f in ipairs(M.pages(dir)) do
    local h, why = M.header(read(dir .. "/" .. f))
    if h then
      entries[#entries + 1] = { name = h.name, path = f, type = h.type }
    else
      problems[#problems + 1] = f .. ": " .. why
    end
  end
  table.sort(entries, function(a, b)
    return a.name < b.name
  end)
  local counts = {}
  for _, e in ipairs(entries) do
    counts[e.type] = (counts[e.type] or 0) + 1
  end
  local enc = vim.json.encode
  local out = { "{", '  "entries": [' }
  for i, e in ipairs(entries) do
    out[#out + 1] = ('    { "name": %s, "path": %s, "type": %s }%s'):format(
      enc(e.name),
      enc(e.path),
      enc(e.type),
      i < #entries and "," or ""
    )
  end
  out[#out + 1] = "  ],"
  out[#out + 1] = '  "types": ['
  local used = vim.tbl_filter(function(t)
    return counts[t]
  end, M.TYPES)
  for i, t in ipairs(used) do
    out[#out + 1] = ('    { "name": %s, "count": %d, "slug": %s }%s'):format(
      enc(t),
      counts[t],
      enc(t),
      i < #used and "," or ""
    )
  end
  out[#out + 1] = "  ]"
  out[#out + 1] = "}"
  return table.concat(out, "\n") .. "\n", problems
end

-- Coverage -------------------------------------------------------------------------------------

--- What the plugin exposes and is not documented as a public item: helpers `ui` and the handle
--- hold for the plugin itself. Anything else public needs a page.
M.INTERNAL = {
  ui = { "has_ui", "launch", "open_lists", "wire", "choose" },
  handle = {},
}

local function sorted(set)
  local out = vim.tbl_keys(set)
  table.sort(out)
  return out
end

--- The public surface, read from the code: `ui.*` constructors and functions, handle methods
--- (`function Handle:name` in ui.lua), `:OpenTUI` subcommands, top-level `setup()` keys.
--- @param root string plugin root, already on the runtimepath
--- @return { ui: string[], handle: string[], subcommands: string[], setup_keys: string[] }
function M.surface(root)
  local ui = {}
  for k, v in pairs(require "opentui.ui") do
    local callable = type(v) == "function" or (type(v) == "table" and getmetatable(v) and getmetatable(v).__call)
    if callable or k == "features" then
      ui[k] = true
    end
  end
  local handle = {}
  for name in read(root .. "/lua/opentui/ui.lua"):gmatch "\nfunction Handle:([%a][%w_]*)" do
    handle[name] = true
  end
  local sub = {}
  for k in pairs(require("opentui.commands").subcommands) do
    sub[k] = true
  end
  local keys = {}
  for k in pairs(require("opentui.config").defaults) do
    keys[k] = true
  end
  keys.bin = true
  return { ui = sorted(ui), handle = sorted(handle), subcommands = sorted(sub), setup_keys = sorted(keys) }
end

--- Problems for every public item of `surface` that has no page in `dir`: `ui.<name>.md`,
--- `handle.<name>.md`, a `:OpenTUI <sub>` line in commands.md, a `<key>` mention in opentui.setup.md.
--- @param surface table see surface
--- @param dir string
--- @return string[] problems
function M.coverage(surface, dir)
  local problems = {}
  local function has(file)
    return vim.uv.fs_stat(dir .. "/" .. file) ~= nil
  end
  local function skip(group, name)
    return vim.tbl_contains(M.INTERNAL[group] or {}, name)
  end
  for _, n in ipairs(surface.ui) do
    if not skip("ui", n) and not has("ui." .. n .. ".md") then
      problems[#problems + 1] = ("coverage: ui.%s has no page (ui.%s.md); an internal helper goes in INTERNAL.ui"):format(
        n,
        n
      )
    end
  end
  for _, n in ipairs(surface.handle) do
    if not skip("handle", n) and not has("handle." .. n .. ".md") then
      problems[#problems + 1] = ("coverage: handle method %s has no page (handle.%s.md)"):format(n, n)
    end
  end
  local commands = has "commands.md" and read(dir .. "/commands.md") or ""
  for _, n in ipairs(surface.subcommands) do
    if not commands:find(":OpenTUI " .. n, 1, true) then
      problems[#problems + 1] = ("coverage: :OpenTUI %s is not described in commands.md"):format(n)
    end
  end
  local setup = has "opentui.setup.md" and read(dir .. "/opentui.setup.md") or ""
  for _, k in ipairs(surface.setup_keys) do
    if not setup:find("`" .. k .. "[%s`=.%[]") then
      problems[#problems + 1] = ("coverage: setup key `%s` is not documented in opentui.setup.md"):format(k)
    end
  end
  return problems
end

-- Running examples -----------------------------------------------------------------------------

local function tidy(text)
  local lines = vim.split(text, "\n", { plain = true })
  for i, l in ipairs(lines) do
    lines[i] = (l:gsub("%s+$", ""))
  end
  while #lines > 0 and lines[#lines] == "" do
    lines[#lines] = nil
  end
  return table.concat(lines, "\n")
end

local function script_of(keys)
  local steps = {}
  for tok in (keys or ""):gmatch "[^,]+" do
    local w, h = tok:match "^resize:(%d+)x(%d+)$"
    local name, json = tok:match "^emit:([^=]+)=(.+)$"
    name = name or tok:match "^emit:([^=]+)$"
    if tok == "wait" then
      steps[#steps + 1] = { wait = "idle" }
    elseif w then
      steps[#steps + 1] = { resize = { tonumber(w), tonumber(h) } }
    elseif name then
      -- `emit:files` or `emit:files={"count":3}` (no spaces or commas in the payload): h:emit(name, payload)
      steps[#steps + 1] = { emit = name, payload = json and vim.json.decode(json) or nil }
    else
      steps[#steps + 1] = { key = tok }
    end
  end
  steps[#steps + 1] = { frame = "f" }
  return steps
end

--- Run `argv`; error with its stderr when it fails.
local function sh(argv)
  local r = vim.system(argv, { text = true }):wait(60000)
  if r.code ~= 0 then
    error(("%s failed (%s): %s"):format(argv[1], tostring(r.code), r.stderr or ""), 0)
  end
  return r
end

local function frame_from(tmp, r)
  local f = tmp .. "/frames/f.txt"
  if vim.uv.fs_stat(f) == nil then
    local ended = vim.uv.fs_stat(tmp .. "/frames/effects.json") and read(tmp .. "/frames/effects.json") or ""
    local reason = ended:match '"exited": "(%w+)"' or "?"
    local why = reason == "error" and ("the app threw: " .. vim.trim((r.stderr or ""):sub(1, 400)))
      or ("the window ended (%s) before the frame: a key closed it"):format(reason)
    error(why, 0)
  end
  return tidy(read(f))
end

local function size_of(attrs)
  local s = attrs.size or "60x16"
  assert(s:match "^%d+x%d+$", "size must be WxH, got " .. s)
  return s
end

--- A fresh dir for one example.
local function scratch()
  local tmp = vim.fn.tempname()
  vim.fn.mkdir(tmp .. "/frames", "p")
  return tmp
end

local function show(v)
  if type(v) == "string" then
    return v
  end
  return vim.inspect(v)
end

--- Close every float an example left open.
local function close_floats()
  for _, w in ipairs(vim.api.nvim_list_wins()) do
    if vim.api.nvim_win_get_config(w).relative ~= "" then
      pcall(vim.api.nvim_win_close, w, true)
    end
  end
end

--- The output of one example.
--- @param ex table
--- @param env { bin: string, fake: table, ui: table, rpc: table }
--- @return string output
function M.run(ex, env)
  local tmp = scratch()
  local ok, res = pcall(function()
    if ex.lang == "tsx" then
      write(tmp .. "/example.tsx", ex.code .. "\n")
      write(tmp .. "/script.json", vim.json.encode(script_of(ex.attrs.keys)))
      local r = sh {
        env.bin,
        "app",
        tmp .. "/example.tsx",
        "--script=" .. tmp .. "/script.json",
        "--frames=" .. tmp .. "/frames",
        "--size=" .. size_of(ex.attrs),
      }
      return frame_from(tmp, r)
    end
    -- lua: every window opens through the fake host, so nothing real is drawn or started
    -- every example starts from the default config, whatever the one before it set up
    env.config.resolve {}
    local rec = env.fake.rig()
    local ui = env.ui
    if ex.attrs.value then
      ui.has_ui = function()
        return false
      end
    end
    if ex.attrs.popup then
      -- the real renderer choice, so `renderer = "popup"` opens the popup.nvim fallback
      ui.choose = env.choose
    end
    local term_open = require("opentui.term").open
    local function finish()
      require("opentui.term").open = term_open
      rec.done()
      close_floats()
    end
    local fn, err = loadstring(ex.code, "=example")
    if not fn then
      finish()
      error(err, 0)
    end
    local packed = vim.F.pack_len(pcall(fn))
    if not packed[1] then
      finish()
      error(tostring(packed[2]), 0)
    end
    if ex.attrs.value then
      finish()
      if packed.n < 2 then
        error("a `value` example must return something", 0)
      end
      local parts = {}
      for i = 2, packed.n do
        parts[#parts + 1] = (show(packed[i]):gsub("example:%d+: ", ""))
      end
      return tidy(table.concat(parts, "\n"))
    end
    -- frame: the host says hello, Lua answers with the mount; the spec in it is what the host draws
    if not rec.opts then
      finish()
      error("a `frame` example must open a window with ui.* (nothing was launched)", 0)
    end
    local id = rec.opts.env.OPENTUI_NVIM_SESSION
    rec.peer(id, "hello", { protocol = env.rpc.PROTOCOL, binary_version = "0.1.0", kind = "host", chan = 5 })
    rec.peer(id, "event", { action = "ready" })
    local mount = rec.last "mount"
    local spec = mount and mount.payload.spec
    if not spec then
      finish()
      error("the window sent no mount", 0)
    end
    if spec.kind == "app" then
      finish()
      error("an app is drawn from its .tsx: use a `tsx frame` example", 0)
    end
    write(tmp .. "/spec.json", vim.json.encode(spec))
    local size = size_of(ex.attrs)
    local function draw(steps)
      write(tmp .. "/script.json", vim.json.encode(steps))
      vim.fn.delete(tmp .. "/frames", "rf")
      vim.fn.mkdir(tmp .. "/frames", "p")
      local r = sh {
        env.bin,
        "host",
        "--spec=" .. tmp .. "/spec.json",
        "--script=" .. tmp .. "/script.json",
        "--frames=" .. tmp .. "/frames",
        "--size=" .. size,
      }
      return r
    end
    -- What Lua patched between opening the window and the first frame (h:set_rows, h:select,
    -- h:mark, h:busy ...) reaches the host as `patch` messages once it is ready: play them first.
    local function patches_since(n)
      local out = {}
      for i = n + 1, #rec.sent do
        local m = rec.sent[i].env
        if m.name == "patch" then
          out[#out + 1] = { patch = m.payload.ops }
        end
      end
      return out
    end
    local mount_at = 0
    for i, m in ipairs(rec.sent) do
      if m.env.name == "mount" then
        mount_at = i
      end
    end
    local base = patches_since(mount_at)
    if #base > 0 then
      base[#base + 1] = { wait = "idle" }
    end
    local keys = script_of(ex.attrs.keys)
    local frame_step = table.remove(keys)
    local steps = vim.list_extend(vim.list_extend({}, base), keys)
    steps[#steps + 1] = frame_step
    local r = draw(steps)
    -- Lua answers what the window asks for (a preview, the children of a lazy node): the events
    -- the host raised go to the plugin's own callbacks, and what Lua patches back is played into
    -- a second run, so the frame shows the finished window, not "Loading…".
    local effects = vim.json.decode(read(tmp .. "/frames/effects.json")).effects or {}
    local sent_before = #rec.sent
    local asked = false
    for _, e in ipairs(effects) do
      local action = e.event and e.event.action
      if action == "preview" or action == "expand" then
        asked = true
        rec.peer(id, "event", e.event)
      end
    end
    if asked then
      vim.wait(150)
      local answers = patches_since(sent_before)
      if #answers > 0 then
        local second = vim.list_extend({}, steps)
        table.remove(second)
        second[#second + 1] = { wait = "idle" }
        vim.list_extend(second, answers)
        second[#second + 1] = frame_step
        r = draw(second)
      end
    end
    finish()
    return frame_from(tmp, r)
  end)
  vim.fn.delete(tmp, "rf")
  if not ok then
    error(res, 0)
  end
  return res
end

--- Fill every example's output in `text`.
--- @param name string for messages
--- @param text string
--- @param env table see run
--- @return string new text
--- @return string[] failures
function M.fill(name, text, env)
  local items = M.parse(text)
  local failures = {}
  local n = 0
  for _, it in ipairs(items) do
    if it.type == "example" then
      n = n + 1
      local ok, out = pcall(M.run, it, env)
      if ok then
        it.output = out
      else
        failures[#failures + 1] = ("%s: example %d: %s"):format(name, n, tostring(out))
      end
    end
  end
  return M.render(items), failures
end

return M
