--- `make docs` against the real binary: every committed output equals what the code and the host
--- draw now, and running the generator twice changes nothing. Skipped (listed as pending) when the
--- binary is not built.
local root = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h:h:h")
local bin = root .. "/bin/opentui-nvim"

local function gen(mode, dir)
  local r = vim
    .system(
      { "nvim", "--headless", "-u", "NONE", "-l", root .. "/scripts/gen_docs.lua", mode, "--dir=" .. dir },
      { text = true, cwd = root }
    )
    :wait(240000)
  return r.code, (r.stdout or "") .. (r.stderr or "")
end

local function read_all(dir)
  local out = {}
  for _, f in ipairs(vim.fn.globpath(dir, "*", false, true)) do
    out[vim.fn.fnamemodify(f, ":t")] = table.concat(vim.fn.readfile(f, "b"), "\n")
  end
  return out
end

describe("docs generator", function()
  if vim.fn.executable(bin) == 0 then
    pending("docs are current", "bin/opentui-nvim is not built (make build)")
    return
  end

  it("finds every committed page and output current", function()
    local code, out = gen("check", root .. "/docs/api")
    eq(0, code, out)
  end)

  it("is idempotent: writing twice over a copy changes nothing", function()
    local copy = tmpdir()
    vim.fn.system { "cp", "-r", root .. "/docs/api/.", copy }
    local before = read_all(copy)
    local code, out = gen("write", copy)
    eq(0, code, out)
    eq(before, read_all(copy), "first write changed the committed docs")
    code, out = gen("write", copy)
    eq(0, code, out)
    eq(before, read_all(copy), "second write changed the docs")
  end)

  it("reports a stale output", function()
    local copy = tmpdir()
    vim.fn.system { "cp", "-r", root .. "/docs/api/.", copy }
    local f = copy .. "/ui.confirm.sync.md"
    local text = table.concat(vim.fn.readfile(f), "\n")
    local changed = text:gsub("```output\nn\n```", "```output\ny\n```")
    ok(changed ~= text, "fixture: expected the sync example output `n`")
    vim.fn.writefile(vim.split(changed, "\n"), f)
    local code, out = gen("check", copy)
    eq(1, code)
    ok(out:find("ui.confirm.sync.md is stale", 1, true), out)
  end)

  it("reports a page missing from index.json", function()
    local copy = tmpdir()
    vim.fn.system { "cp", "-r", root .. "/docs/api/.", copy }
    local idx = table.concat(vim.fn.readfile(copy .. "/index.json"), "\n")
    local cut = idx:gsub('    { "name": "ui.list"[^\n]*\n', "")
    ok(cut ~= idx, "fixture: ui.list entry")
    vim.fn.writefile(vim.split(cut, "\n"), copy .. "/index.json")
    local code, out = gen("check", copy)
    eq(1, code)
    ok(out:find("index.json is stale", 1, true), out)
  end)
end)
