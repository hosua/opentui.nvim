--- Neovim key notation (`<Space>`, `<C-x>`, `x`) as the TUI names keys, and as the legend shows
--- them. Pure. The TypeScript twin is `fromNvimKey` in ts/src/lib/keys.ts.
local M = {}

local NAMES = {
  cr = "return",
  enter = "return",
  esc = "escape",
  space = "space",
  tab = "tab",
  bs = "backspace",
  up = "up",
  down = "down",
  left = "left",
  right = "right",
  ["s-tab"] = "S-tab",
  ["s-down"] = "S-down",
  ["s-up"] = "S-up",
}

--- Keys the window owns (standard navigation). A plugin key on one of these is rejected.
--- `<Space>` is only reserved when the list has `multi`.
M.RESERVED = {
  "j",
  "k",
  "J",
  "K",
  "l",
  "h",
  "g",
  "G",
  "z",
  "/",
  "n",
  "N",
  "q",
  "<CR>",
  "<Tab>",
  "<Esc>",
  "<C-d>",
  "<C-u>",
  "<Down>",
  "<Up>",
}

--- @param key string
--- @return string|nil name the TUI's key name, nil when the notation is not supported
function M.to_tui(key)
  local inner = type(key) == "string" and key:match "^<(.+)>$"
  if not inner then
    if type(key) == "string" and vim.fn.strchars(key) == 1 and key > " " then
      return key
    end
    return nil
  end
  local ctrl = inner:match "^[Cc]%-(.)$"
  if ctrl then
    return "C-" .. ctrl:lower()
  end
  return NAMES[inner:lower()]
end

local ICONS = {
  ["return"] = "⏎",
  space = "␣",
  tab = "⇥",
  backspace = "⌫",
  ["S-down"] = "⇧↓",
  ["S-up"] = "⇧↑",
  up = "↑",
  down = "↓",
  left = "←",
  right = "→",
  escape = "esc",
}

--- The key as a legend shows it: icons for Enter, Space, Tab, Backspace and the arrows, text
--- otherwise (`<C-x>` stays `<C-x>`).
--- @param key string Neovim notation
--- @return string
function M.icon(key)
  local name = M.to_tui(key)
  if key:match "^<[sS]%-[cC][rR]>$" then
    return "⇧⏎"
  end
  if name and ICONS[name] then
    return ICONS[name]
  end
  if name and name:match "^C%-" then
    return ("<%s>"):format(name)
  end
  return key
end

--- @param key string Neovim notation
--- @param multi boolean
--- @return boolean
function M.is_reserved(key, multi)
  local norm = M.to_tui(key)
  for _, r in ipairs(M.RESERVED) do
    if r == key or (norm and M.to_tui(r) == norm) then
      return true
    end
  end
  return multi and norm == "space" or false
end

return M
