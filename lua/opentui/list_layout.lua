--- How big a list window wants to be when it is laid out like keymap-helper's (section_style =
--- "inline", or sections with groups): the width of its content, one column or two, the height.
--- Pure numbers: the same rules as ts/src/lib/layout.ts and the list view, so the float opens at
--- the width the TUI then lays the list out in.
local M = {}

M.GUTTER = 2
--- Shortest label kept when a column is squeezed.
M.MIN_LABEL = 24
--- Widest one column grows when `max_width` is not given.
M.MAX_WIDTH = 96

local function wid(s)
  return vim.fn.strdisplaywidth(s or "")
end

--- One column or two (layout.ncols in the TUI).
--- @param option "auto"|1|2
--- @param o { avail: integer, content: integer, nblocks: integer, min_col: integer, min_width: integer|nil }
--- @return 1|2
function M.ncols(option, o)
  if option == 1 or o.nblocks < 2 then
    return 1
  end
  if option == 2 then
    return 2
  end
  local width = math.min(math.max(2 * o.content + M.GUTTER, o.min_width or 0), o.avail)
  local col = math.floor((width - M.GUTTER) / 2)
  return col >= math.min(o.content, o.min_col) and 2 or 1
end

--- Height of blocks[i..j] in one column; a block's leading blank is dropped when it starts the column.
local function span(blocks, i, j)
  if i > j then
    return 0
  end
  local h = 0
  for k = i, j do
    h = h + blocks[k].h
  end
  if blocks[i].lead then
    h = h - 1
  end
  return h
end

--- Where to cut the blocks into two columns so the taller one is as short as possible (left wins ties).
--- @return integer last block of the left column
function M.balance(blocks)
  local best, best_h = #blocks, math.huge
  for k = 1, #blocks do
    local h = math.max(span(blocks, 1, k), span(blocks, k + 1, #blocks))
    if h < best_h then
      best, best_h = k, h
    end
  end
  return best
end

--- The plain text of an intro line.
--- @param line string|table
--- @return string
function M.plain(line)
  if type(line) == "table" then
    local out = {}
    for i, seg in ipairs(line.segs) do
      out[i] = seg.t
    end
    return table.concat(out)
  end
  return line
end

--- Does this list use the inline layout (so `estimate` must too)?
--- @param norm table
--- @return boolean
function M.applies(norm)
  if norm.section_style == "inline" then
    return true
  end
  for _, s in ipairs(norm.sections) do
    if s.groups then
      return true
    end
  end
  return false
end

--- Window size in cells (border included) for a list laid out inline.
--- @param norm table a normalised list spec
--- @param opts { avail: integer|nil }|nil avail: the widest inner width the window may have
--- @return integer width, integer height
function M.estimate(norm, opts)
  opts = opts or {}
  local avail = opts.avail or (math.floor(vim.o.columns * 0.92) - 2)
  local max_width = norm.max_width or M.MAX_WIDTH
  local rc = norm.row_columns or {}
  local mode_w = rc.mode or 5
  local inline = norm.section_style == "inline"
  local indent = inline and 2 or 0

  local lhs_w = 3
  for _, s in ipairs(norm.sections) do
    if not s.collapsed and s.rows ~= "loading" then
      for _, r in ipairs(s.rows) do
        lhs_w = math.max(lhs_w, wid(r.lhs))
      end
    end
  end
  lhs_w = math.min(lhs_w, rc.lhs_max or 22)

  local content = 20
  local function see(width)
    content = math.max(content, width + 1)
  end

  local blocks = {}
  for i, s in ipairs(norm.sections) do
    local open = not s.collapsed
    local count = s.rows == "loading" and "…" or tostring(#s.rows)
    local header = (" "):rep(indent) .. "▾ " .. s.title .. " (" .. count .. ")"
    if s.subtitle then
      header = header .. "  ·  " .. s.subtitle
    end
    see(wid(header))
    local block = { h = (i > 1 and 1 or 0) + 1, lead = i > 1 }
    blocks[#blocks + 1] = block
    if open then
      if s.rows == "loading" or #s.rows == 0 then
        block.h = block.h + 1
      else
        local groups = s.groups or { { rows = s.rows } }
        for g, group in ipairs(groups) do
          if group.title and #group.rows > 0 then
            if g > 1 then
              block = { h = 0, lead = true }
              blocks[#blocks + 1] = block
            end
            see(wid(group.title) + 2)
            block.h = block.h + 2
          end
          for _, r in ipairs(group.rows) do
            see(4 + mode_w + 1 + lhs_w + 1 + wid(r.label))
            block.h = block.h + 1
          end
        end
      end
    end
  end

  local intro_w, intro_h = 0, 0
  if norm.intro and #norm.intro > 0 then
    intro_w = wid("  ▾ " .. (norm.intro_title or "How to read this window")) + 1
    intro_h = 2
    if not norm.intro_collapsed then
      intro_h = intro_h + #norm.intro
      for _, l in ipairs(norm.intro) do
        intro_w = math.max(intro_w, 4 + wid(M.plain(l)) + 1)
      end
    end
  end

  local min_col = 4 + mode_w + 1 + lhs_w + 1 + (norm.label_min or M.MIN_LABEL) + 1
  local n = M.ncols(norm.columns or "auto", {
    avail = avail,
    content = math.min(content, max_width),
    nblocks = #blocks,
    min_col = min_col,
  })
  local col = math.min(content, max_width)
  local width
  if n == 2 then
    width = math.max(2 * col + M.GUTTER, math.min(intro_w, max_width * 2 + M.GUTTER))
  else
    width = math.max(col, math.min(intro_w, max_width))
  end
  width = math.min(width, math.max(avail, 0))

  local body = 0
  if n == 1 then
    for _, b in ipairs(blocks) do
      body = body + b.h
    end
    if blocks[1] and blocks[1].lead then
      body = body - 1
    end
  else
    local k = M.balance(blocks)
    body = math.max(span(blocks, 1, k), span(blocks, k + 1, #blocks))
  end
  return width + 2, intro_h + body + 2
end

return M
