--- opentui.heap: the C heap goes back to the OS after a window closes (glibc malloc_trim), debounced,
--- glibc only, off with `trim_heap = false`.
local heap = require "opentui.heap"
local config = require "opentui.config"
local rig = require("fake_host").rig
local ui = require "opentui.ui"

local function anon_mib()
  for l in io.lines "/proc/self/status" do
    local kb = l:match "^RssAnon:%s+(%d+) kB"
    if kb then
      return tonumber(kb) / 1024
    end
  end
end

local function wait_idle()
  vim.wait(1000, function()
    return not heap.pending()
  end, 5)
end

describe("heap", function()
  local delay = heap.DELAY
  local function reset()
    heap.cancel()
    heap.DELAY = 20
    config.resolve {}
  end

  it("is on by default and `trim_heap = false` turns it off", function()
    eq(true, config.defaults.trim_heap)
    reset()
    config.resolve { trim_heap = false }
    heap.release()
    eq(false, heap.pending())
    config.resolve {}
  end)

  it("asking five times in a row runs one collection and trim, after the delay", function()
    if not heap.supported() then
      return
    end
    reset()
    local before = heap.runs()
    for _ = 1, 5 do
      heap.release()
    end
    eq(true, heap.pending())
    eq(before, heap.runs(), "nothing runs before the delay")
    wait_idle()
    eq(before + 1, heap.runs())
    eq(false, heap.pending())
    heap.DELAY = delay
  end)

  it("a close of a window asks for a trim", function()
    if not heap.supported() then
      return
    end
    reset()
    local rec = rig()
    local h = ui.list {
      id = "heap.list",
      title = "Heap",
      sections = { { id = "a", title = "A", rows = { { id = "r1", label = "one" } } } },
    }
    local id = rec.opts.env.OPENTUI_NVIM_SESSION
    rec.peer(id, "hello", { protocol = 1, binary_version = "0.1.0", kind = "list", chan = 5 })
    rec.peer(id, "event", { action = "ready" })
    eq(false, heap.pending(), "an open window asks for nothing")
    h:close()
    rec.peer(id, "closing", { reason = "quit" })
    rec.exit(0)
    eq(true, heap.pending())
    local runs = heap.runs()
    wait_idle()
    eq(runs + 1, heap.runs())
    rec.done()
    heap.DELAY = delay
  end)

  it("a dropped table that a hot loop was traced on is freed by trim(), not by the collector alone", function()
    local function lua_mib()
      for _ = 1, 3 do
        collectgarbage "collect"
      end
      return collectgarbage "count" / 1024
    end
    -- the shape of a plugin's index builder: entries grouped by type in one loop
    local function build(entries)
      local by_name, groups = {}, {}
      local function group(name)
        local g = by_name[name]
        if not g then
          g = { name = name, entries = {} }
          by_name[name] = g
          groups[#groups + 1] = g
        end
        return g
      end
      for _, e in ipairs(entries) do
        local g = group(e.type ~= "" and e.type or "Other")
        g.entries[#g.entries + 1] = e
      end
      return groups
    end
    jit.flush()
    local base = lua_mib()
    do
      local entries = {}
      for i = 1, 50000 do
        entries[i] = { name = "n" .. i, path = "p" .. i, type = "T" .. (i % 3) }
      end
      build(entries)
    end
    local pinned = lua_mib() - base
    heap.trim()
    local after = lua_mib() - base
    ok(pinned > 5, ("a trace pinned the dropped table: +%.1f MiB after two full collections"):format(pinned))
    ok(after < 1, ("trim() flushed the traces: +%.1f MiB left"):format(after))
  end)

  it("an unsupported libc does nothing and does not raise", function()
    reset()
    -- a stand-in for musl: no malloc_trim
    local real = heap.supported
    heap.supported = function()
      return false
    end
    heap.release()
    eq(false, heap.pending())
    heap.supported = real
    heap.DELAY = delay
  end)

  it("gives freed C memory back: 40 MiB freed below a live chunk is released by trim()", function()
    if not heap.supported() then
      return
    end
    local ffi = require "ffi"
    pcall(ffi.cdef, "void *malloc(size_t n); void free(void *p);")
    -- 20 000 chunks of 2 KB written to, then all but the last freed: the heap top is pinned, so glibc
    -- keeps the free pages until malloc_trim walks them
    local n, size = 20000, 2000
    local chunks = {}
    for i = 1, n do
      local p = ffi.C.malloc(size)
      ffi.fill(p, size, 1)
      chunks[i] = p
    end
    local held = anon_mib()
    for i = 1, n - 1 do
      ffi.C.free(chunks[i])
    end
    local freed = anon_mib()
    ok(heap.trim(), "malloc_trim released something")
    local trimmed = anon_mib()
    ffi.C.free(chunks[n])
    ok(held - trimmed > 30, ("RssAnon %.1f -> freed %.1f -> trimmed %.1f MiB"):format(held, freed, trimmed))
    ok(
      freed - trimmed > 30,
      ("free() alone kept the pages (%.1f MiB), trim returned them (%.1f)"):format(freed, trimmed)
    )
  end)
end)
