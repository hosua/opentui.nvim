--- Give Neovim's C heap back to the kernel after a window closes.
---
--- A window builds tables, strings and msgpack buffers in Neovim; the plugin drops them on close, but
--- glibc keeps the freed chunks that sit below a live one (heap fragmentation), so the server's RSS
--- stays high although nothing holds the memory. `malloc_trim(0)` hands every whole free page back.
--- It does nothing for LuaJIT's own allocator (that heap only shrinks when a whole segment is free),
--- so a full collection runs first: the plugin's closed tables are then free C memory as well.
--- Before it, `jit.flush()`: a compiled trace holds the tables a hot loop was recorded on as GC
--- constants, so a 50 000-entry index that a plugin built with one loop stays alive (+17 MB) after the
--- plugin dropped it, however often the collector runs, until the traces are thrown away. They are
--- recorded again the next time code gets hot.
---
--- Glibc only (Linux with `malloc_trim`); musl, macOS and Windows skip it. Debounced: the work runs
--- DELAY ms after the last window closed, so a plugin that opens the next window at once (a list
--- that hands over to a viewer) pays nothing. Off with `setup { trim_heap = false }`.
local M = {}

--- Milliseconds after the last close before the collection and the trim run.
M.DELAY = 300

local timer
local ffi_ok, ffi = pcall(require, "ffi")
local trim_fn
local runs = 0

--- The `malloc_trim` of this libc, or nil when there is none (not Linux, musl, no LuaJIT ffi).
--- @return fun(pad: integer): integer|nil
local function find_trim()
  if trim_fn ~= nil then
    return trim_fn or nil
  end
  trim_fn = false
  if ffi_ok and jit and jit.os == "Linux" then
    pcall(ffi.cdef, "int malloc_trim(size_t pad);")
    local ok, fn = pcall(function()
      return ffi.C.malloc_trim
    end)
    if ok and fn then
      trim_fn = function(pad)
        return ffi.C.malloc_trim(pad)
      end
    end
  end
  return trim_fn or nil
end

--- Whether this Neovim can trim its heap.
--- @return boolean
function M.supported()
  return find_trim() ~= nil
end

--- Drop the compiled traces, collect Lua garbage, then trim the C heap, now.
--- @return boolean trimmed true when glibc released memory
function M.trim()
  if jit and jit.flush then
    jit.flush()
  end
  collectgarbage "collect"
  runs = runs + 1
  local fn = find_trim()
  if not fn then
    return false
  end
  local ok, released = pcall(fn, 0)
  return ok and released == 1
end

--- How many collections-and-trims ran (for tests and `:checkhealth`).
--- @return integer
function M.runs()
  return runs
end

--- Whether a trim is waiting for its delay.
--- @return boolean
function M.pending()
  return timer ~= nil
end

local function enabled()
  return require("opentui.config").get().trim_heap ~= false
end

--- Ask for a trim `DELAY` ms from now; asking again moves it back. Does nothing when `trim_heap` is
--- off or the libc cannot trim.
function M.release()
  if not enabled() or not M.supported() then
    return
  end
  if timer then
    timer:stop()
  else
    timer = assert(vim.uv.new_timer())
  end
  timer:start(
    M.DELAY,
    0,
    vim.schedule_wrap(function()
      if timer then
        timer:close()
        timer = nil
      end
      M.trim()
    end)
  )
end

--- Cancel a waiting trim (tests).
function M.cancel()
  if timer then
    timer:stop()
    timer:close()
    timer = nil
  end
end

return M
