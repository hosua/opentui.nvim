--- The API docs (docs/api): every page has the shape of design/docs/12-docs-format.md, every
--- example has its output, index.json lists every page and nothing else. Pure: nothing is run
--- here; the outputs themselves are checked by tests/integration/docs_spec.lua and `make docs-check`.
local root = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h:h:h")
package.path = root .. "/scripts/?.lua;" .. package.path
local lib = require "docs_lib"
local dir = root .. "/docs/api"

local PAGE = [[
# thing
<!-- type: function -->
Does a thing.

## Fields

- `a`: one.

## Examples

```lua value
return 1
```

```output
1
```

```lua frame size=20x5
print("x")
```

```output
frame
```

## Errors

- none

## Feature flag

- none
]]

describe("docs_lib", function()
  it("parses a page and renders it back byte for byte", function()
    local items = lib.parse(PAGE)
    eq(2, #lib.examples(items))
    eq("1", lib.examples(items)[1].output)
    eq("frame", lib.examples(items)[2].output)
    eq(true, lib.examples(items)[2].attrs.frame)
    eq("20x5", lib.examples(items)[2].attrs.size)
    eq(PAGE, lib.render(items))
  end)

  it("accepts the page shape", function()
    eq({}, lib.check_shape(PAGE))
  end)

  it("names what is wrong with a page", function()
    local function problems(text)
      return table.concat(lib.check_shape(text), "\n")
    end
    ok(problems(PAGE:gsub("## Errors", "## Problems")):find "sections must be", "section names")
    ok(problems(PAGE:gsub("<!%-%- type: function %-%->", "")):find "line 2", "type line")
    ok(problems(PAGE:gsub("<!%-%- type: function %-%->", "<!-- type: nope -->")):find "not one of", "type value")
    ok(problems(PAGE:gsub("Does a thing%.", "")):find "no summary", "summary")
    ok(problems(PAGE:gsub("%- `a`: one%.", "text")):find "bullet list", "bullets")
    local one = PAGE:gsub("```lua frame.-```output\nframe\n```\n", "")
    ok(problems(one):find "at least 2 examples", "two examples")
    local bare = PAGE:gsub("\n```output\n1\n```", "")
    ok(problems(bare):find "no output block", "output block")
  end)

  it("builds an index that is sorted and keeps type counts", function()
    local d = tmpdir()
    lib.write(d .. "/b.md", (PAGE:gsub("# thing", "# b.thing")))
    lib.write(d .. "/a.md", (PAGE:gsub("# thing", "# a.thing"):gsub("function", "concept")))
    local text, problems = lib.index(d)
    eq({}, problems)
    local idx = vim.json.decode(text)
    eq(
      { { name = "a.thing", path = "a.md", type = "concept" }, { name = "b.thing", path = "b.md", type = "function" } },
      idx.entries
    )
    eq(
      { { name = "function", count = 1, slug = "function" }, { name = "concept", count = 1, slug = "concept" } },
      idx.types
    )
    eq(text, (lib.index(d)))
  end)
end)

--- A page without its fenced blocks: links and flag names in examples are not claims.
local function prose(text)
  return (text:gsub("```.-\n```", ""))
end

describe("docs/api", function()
  local pages = lib.pages(dir)

  it("has pages", function()
    ok(#pages >= 1, "no pages under docs/api")
  end)

  it("every page has the required shape and its examples have outputs", function()
    for _, f in ipairs(pages) do
      eq({}, lib.check_shape(lib.read(dir .. "/" .. f)), f)
    end
  end)

  it("every page is named after its file", function()
    for _, f in ipairs(pages) do
      local h = lib.header(lib.read(dir .. "/" .. f))
      -- the file is the name, spaces written as hyphens
      eq(f, h and (h.name:gsub(" ", "-") .. ".md") or "no header", f)
    end
  end)

  it("index.json lists every page and nothing else", function()
    local idx = vim.json.decode(lib.read(dir .. "/index.json"))
    local listed = {}
    for _, e in ipairs(idx.entries) do
      local keys = vim.tbl_keys(e)
      table.sort(keys)
      eq({ "name", "path", "type" }, keys, "entry keys")
      table.insert(listed, e.path)
    end
    table.sort(listed)
    eq(pages, listed)
    local expected = lib.index(dir)
    eq(expected, lib.read(dir .. "/index.json"), "index.json is stale: run `make docs`")
  end)

  it("links between pages point at pages that exist", function()
    local known = {}
    for _, f in ipairs(pages) do
      known[f] = true
    end
    for _, f in ipairs(pages) do
      for target in prose(lib.read(dir .. "/" .. f)):gmatch "%]%(([%w%._%-]+%.md)%)" do
        ok(known[target], ("%s links to %s, which is not a page"):format(f, target))
      end
    end
  end)

  it("every ui.features flag a page names is a flag", function()
    local features = require("opentui.features").list()
    for _, f in ipairs(pages) do
      for name in prose(lib.read(dir .. "/" .. f)):gmatch "ui%.features%.([%w_]+)" do
        ok(features[name] ~= nil, ("%s names ui.features.%s, which is not a flag"):format(f, name))
      end
    end
  end)

  it("documents the whole public API", function()
    local known = {}
    for _, f in ipairs(pages) do
      known[(f:gsub("%.md$", ""))] = true
    end
    local expected = {
      -- windows and dialogs
      "ui.list",
      "ui.table",
      "ui.tree",
      "ui.tabs",
      "ui.preview",
      "ui.app",
      "ui.confirm",
      "ui.confirm.sync",
      "ui.confirm.yn",
      "ui.confirm.ync",
      "ui.input",
      "ui.form",
      "ui.toast",
      "ui.notice",
      "ui.features",
      -- the handle
      "handle.update",
      "handle.set_rows",
      "handle.set_title",
      "handle.marks",
      "handle.mark",
      "handle.select",
      "handle.select_tab",
      "handle.add_tab",
      "handle.remove_tab",
      "handle.emit",
      "handle.busy",
      "handle.idle",
      "handle.close",
      "handle.is_open",
      "handle.focus",
      -- the base module
      "opentui.argv",
      "opentui.run",
      "opentui.open",
      "opentui.ensure",
      "opentui.bin",
      "opentui.setup",
      -- config, keys, levels, theme, messages, commands
      "legend",
      "keys",
      "levels",
      "theme",
      "messages",
      "commands",
      -- the app library
      "app.AppWindow",
      "app.useApp",
      "app.useAppEvent",
      "app.useAppKeys",
      "lib.MdView",
      "lib.Tree",
      "lib.SectionList",
      "lib.usePublishLegend",
      "lib.useListNav",
      -- concepts
      "specs-and-errors",
      "popup-fallback",
      "colours-and-contrast",
      "rule-07-legends",
    }
    for _, name in ipairs(expected) do
      ok(known[name], "no page " .. name .. ".md")
    end
    -- the other way: every public function on ui and every handle method has a page
    local ui = require "opentui.ui"
    for _, fn in ipairs {
      "list",
      "table",
      "tree",
      "preview",
      "tabs",
      "app",
      "confirm",
      "input",
      "form",
      "toast",
      "notice",
    } do
      ok(type(ui[fn]) == "function" or type(ui[fn]) == "table", "ui." .. fn .. " is gone: update the docs")
      ok(known["ui." .. fn], "ui." .. fn .. " has no page")
    end
    local seen = 0
    for _, f in ipairs(pages) do
      if f:match "^handle%." then
        seen = seen + 1
      end
    end
    eq(15, seen, "handle pages")
  end)
end)
