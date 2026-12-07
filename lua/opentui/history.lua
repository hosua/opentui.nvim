--- Input history: the entries a `ui.input { history = <id> }` walks with ↑/↓, kept per id in
--- `stdpath("state")/opentui/history/<id>.json` (a JSON list, newest first, at most `M.CAP` long).
--- A write goes to a temp file and is renamed over the old one, so a crash never leaves half a list.
local M = {}

M.CAP = 100

--- The file of history `id`. An id is a file name: letters, digits, `_`, `.` and `-`.
--- @param id string
--- @return string|nil path, string|nil err
function M.path(id)
  if type(id) ~= "string" or id == "" or id:find "[^%w_.%-]" or id:sub(1, 1) == "." then
    return nil, ("%s is not a history id (letters, digits, _ . - only)"):format(vim.inspect(id))
  end
  return vim.fs.joinpath(vim.fn.stdpath "state", "opentui", "history", id .. ".json")
end

--- Keep strings only, one line each, no duplicates (the first, newest, stays), at most CAP.
--- @param list any
--- @return string[]
function M.clean(list)
  local out, seen = {}, {}
  if type(list) ~= "table" then
    return out
  end
  for _, e in ipairs(list) do
    if type(e) == "string" and e ~= "" and not e:find "\n" and not seen[e] then
      seen[e] = true
      out[#out + 1] = e
      if #out >= M.CAP then
        break
      end
    end
  end
  return out
end

--- The saved entries of `id`, newest first; {} when there is no file or it is not a JSON list.
--- @param id string
--- @return string[]
function M.load(id)
  local path = M.path(id)
  if not path then
    return {}
  end
  local f = io.open(path, "r")
  if not f then
    return {}
  end
  local text = f:read "*a"
  f:close()
  local ok, list = pcall(vim.json.decode, text)
  return ok and M.clean(list) or {}
end

--- Put `text` first in the history of `id` (an earlier copy moves up) and save, atomically.
--- @param id string
--- @param text string
--- @return boolean saved
function M.add(id, text)
  local path = M.path(id)
  if not path or type(text) ~= "string" or text == "" or text:find "\n" then
    return false
  end
  local list = M.load(id)
  table.insert(list, 1, text)
  list = M.clean(list)
  vim.fn.mkdir(vim.fs.dirname(path), "p")
  local tmp = ("%s.%d.tmp"):format(path, vim.uv.os_getpid())
  local f = io.open(tmp, "w")
  if not f then
    return false
  end
  f:write(vim.json.encode(list))
  f:close()
  local ok = vim.uv.fs_rename(tmp, path)
  if not ok then
    os.remove(tmp)
  end
  return ok and true or false
end

return M
