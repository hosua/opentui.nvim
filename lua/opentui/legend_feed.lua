--- A running app can change the key legend in the window's footer. The app appends one JSON
--- line per change to the file named by $OPENTUI_NVIM_LEGEND, either a list of
--- `[key, desc]` pairs or `{ "legend": [[key, desc], ...] }`; the last valid line wins. The
--- TypeScript side is `publishLegend` in "opentui-nvim/legend".
local M = {}

M.ENV = "OPENTUI_NVIM_LEGEND"

--- Parse one line into legend entries, or nil when it is not a legend. Pure.
--- @param line string
--- @return table[]|nil entries { key, desc } pairs
function M.parse_line(line)
  if line == nil or vim.trim(line) == "" then
    return nil
  end
  local ok, data = pcall(vim.json.decode, line)
  if not ok or type(data) ~= "table" then
    return nil
  end
  if not vim.islist(data) and type(data.legend) == "table" then
    data = data.legend
  end
  if not vim.islist(data) then
    return nil
  end
  local out = {}
  for _, e in ipairs(data) do
    if type(e) ~= "table" or type(e[1]) ~= "string" or type(e[2]) ~= "string" then
      return nil
    end
    out[#out + 1] = { e[1], e[2] }
  end
  return out
end

--- The legend in the last valid line of `text`, or nil. A half-written last line is skipped.
--- @param text string
--- @return table[]|nil
function M.parse_last(text)
  local lines = vim.split(text, "\n", { plain = true })
  for i = #lines, 1, -1 do
    local entries = M.parse_line(lines[i])
    if entries then
      return entries
    end
  end
end

--- Poll `path` and call `on_legend(entries)` whenever its last legend changes.
--- @param path string
--- @param on_legend fun(entries: table[])
--- @param interval integer|nil ms, default 150
--- @return fun() stop
function M.watch(path, on_legend, interval)
  local timer = assert(vim.uv.new_timer())
  local last_size, last_text = -1, nil
  local function stop()
    if not timer:is_closing() then
      timer:stop()
      timer:close()
    end
  end
  timer:start(
    0,
    interval or 150,
    vim.schedule_wrap(function()
      local st = vim.uv.fs_stat(path)
      if not st or st.size == last_size then
        return
      end
      last_size = st.size
      local fh = io.open(path, "r")
      if not fh then
        return
      end
      local text = fh:read "*a"
      fh:close()
      local entries = M.parse_last(text)
      local key = entries and vim.json.encode(entries)
      if entries and key ~= last_text then
        last_text = key
        on_legend(entries)
      end
    end)
  )
  return stop
end

return M
