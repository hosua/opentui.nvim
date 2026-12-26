--- How a legend is drawn, read from `setup({ legend = { position, separator, icons } })`. The one
--- place that turns legend entries (`{ key, desc }` pairs) into border text for the Lua floats; the
--- TUI reads the same table from the `mount` message (`legend`) for its own border rows.
---
---   position  "bottom" (the footer), "top" (the title's border row, after the title) or "none"
---   separator the text between two entries
---   icons     keys as icons (⏎ ␣ ⇥ ⌫) or as names (Enter Space Tab BS)
---
--- The key and description colours are highlight groups (OpenTUILegendKey / OpenTUILegendDesc,
--- which follow PopupKey and PopupFooter): the user relinks them, this module never writes a colour.
local M = {}

local dw = vim.fn.strdisplaywidth

--- Icon form of a key, longest first so `⇧⏎` is matched before `⏎`.
local NAMES = {
  { "⇧⏎", "S-Enter" },
  { "⇧⇥", "S-Tab" },
  { "⇧↓", "S-Down" },
  { "⇧↑", "S-Up" },
  { "⏎", "Enter" },
  { "␣", "Space" },
  { "⇥", "Tab" },
  { "⌫", "BS" },
  { "↑", "Up" },
  { "↓", "Down" },
  { "←", "Left" },
  { "→", "Right" },
}

--- Names the TUI writes for a key (`enter`, `space`) and Neovim notation, as icons.
local TO_ICON = {
  enter = "⏎",
  cr = "⏎",
  space = "␣",
  tab = "⇥",
  bs = "⌫",
  backspace = "⌫",
}

--- The legend settings in effect: the config's, filled with the defaults. `position` and `icons` are the
--- rules `legend_position` and `icons` (opentui.settings): `setup({ legend })` overrides them, the saved
--- settings override both.
--- @return { position: string, separator: string, icons: boolean }
function M.get()
  local cfg = require("opentui.config").get()
  local out = vim.tbl_extend("force", vim.deepcopy(require("opentui.config").defaults.legend), cfg.legend or {})
  local rules = require("opentui.settings").legend()
  out.position, out.icons = rules.position, rules.icons
  return out
end

--- One key as the legend shows it. Pure.
--- @param key string a key as an icon (`⏎`), a name (`enter`), or Neovim notation (`<CR>`)
--- @param icons boolean
--- @return string
function M.key_text(key, icons)
  -- a legend key may hold several (`q/Esc`, `j k`, `/ n N`): rewrite the parts, keep the rest as is
  local shown = key:gsub("<([^>]+)>", function(inner)
    if inner:lower() == "s-cr" then
      return "⇧⏎"
    end
    return TO_ICON[inner:lower()]
  end)
  shown = shown:gsub("%f[%w]%a+%f[%W]", function(word)
    -- `Tab` is the word, written out by an app that wants no icon; the TUI's name for the key is `tab`
    return word ~= "Tab" and TO_ICON[word:lower()] or nil
  end)
  if not icons then
    for _, pair in ipairs(NAMES) do
      shown = shown:gsub(pair[1], pair[2])
    end
  end
  return shown
end

--- The entries with their keys written per `icons`. Pure.
--- @param entries table[] `{ key, desc }` pairs or `{ key =, desc = }`
--- @param icons boolean|nil default: the config's
--- @return table[] entries `{ key, desc }`
function M.entries(entries, icons)
  if icons == nil then
    icons = M.get().icons
  end
  local out = {}
  for i, e in ipairs(entries) do
    out[i] = { M.key_text(e.key or e[1], icons), e.desc or e[2] }
  end
  return out
end

--- Whether popup.nvim's `hints.chunks` takes `opts.sep` (an older one only reads its `SEP` field).
--- @return boolean
local function native_sep()
  local ok, chunks = pcall(require("popup.hints").chunks, { { "a", "b" }, { "c", "d" } }, 80, { sep = "|" })
  if not ok then
    return false
  end
  for _, c in ipairs(chunks) do
    if c[1]:find("|", 1, true) then
      return true
    end
  end
  return false
end

--- Footer chunks (`{ text, hl }`) of `entries` that fit `width` cells, with the style's separator.
--- The last entry is never dropped; `drop` names keys (as in `entries`) that go first. popup.nvim's
--- `hints.chunks` does the fit with `opts.sep`; one without it gets its `SEP` field set for the call.
--- @param entries table[] `{ key, desc }` pairs, keys already as they are to be shown
--- @param width integer cells the chunks (with their padding) may use
--- @param o { key_hl: string, desc_hl: string, drop: string[]|nil, separator: string|nil }
--- @return table[]|nil chunks, integer used
function M.chunks(entries, width, o)
  if #entries == 0 then
    return nil, 0
  end
  local hints_mod = require "popup.hints"
  local sep = o.separator or M.get().separator
  local native = native_sep()
  local hints = {}
  for i, e in ipairs(entries) do
    hints[i] = { e[1], e[2], keep = i == #entries or nil }
  end
  local old = hints_mod.SEP
  if not native then
    hints_mod.SEP = sep
  end
  local ok, chunks = pcall(function()
    local function fits(list)
      return dw(" " .. hints_mod.text(list, sep) .. " ") <= width
    end
    for _, key in ipairs(o.drop or {}) do
      if fits(hints) then
        break
      end
      for i, h in ipairs(hints) do
        if h[1] == key and not h.keep then
          table.remove(hints, i)
          break
        end
      end
    end
    return hints_mod.chunks(hints, width, { key_hl = o.key_hl, action_hl = o.desc_hl, sep = native and sep or nil })
  end)
  hints_mod.SEP = old
  if not ok then
    error(chunks, 0)
  end
  local used = 0
  for _, c in ipairs(chunks) do
    used = used + dw(c[1])
  end
  return chunks, used
end

--- What goes in the borders of a window `width` cells wide. Pure given popup.nvim.
---   bottom: title text on top, legend chunks in the footer
---   top:    title text and the legend chunks, one after the other, in the top border
---   none:   title text, no footer
--- @param title string|nil text with its padding, as `" Title "`
--- @param entries table[]|nil `{ key, desc }`, already styled by `M.entries`
--- @param width integer inner width of the float
--- @param o { key_hl: string, desc_hl: string, drop: string[]|nil, position: string|nil, separator: string|nil }
--- @return string|table[]|nil title, table[]|nil footer, integer legend_used cells
function M.border(title, entries, width, o)
  local position = o.position or M.get().position
  if position == "none" or not entries or #entries == 0 then
    return title, nil, 0
  end
  if position == "top" then
    local room = math.max(0, width - dw(title or ""))
    local chunks, used = M.chunks(entries, room, o)
    local out = { { title or "" } }
    for _, c in ipairs(chunks or {}) do
      out[#out + 1] = c
    end
    return out, nil, used
  end
  local chunks, used = M.chunks(entries, width, o)
  return title, chunks, used
end

--- The cells the legend needs in one line, with its padding (for a window that fits its legend).
--- @param entries table[] `{ key, desc }`, styled
--- @param separator string|nil
--- @return integer
function M.width(entries, separator)
  if #entries == 0 then
    return 0
  end
  local sep = separator or M.get().separator
  local parts = {}
  for i, e in ipairs(entries) do
    parts[i] = e[1] .. " " .. e[2]
  end
  return dw(" " .. table.concat(parts, sep) .. " ")
end

return M
