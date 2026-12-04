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
  -- Alt: `<A-x>` or `<M-x>`, a letter keeps its case (`<A-X>` is Alt+Shift+x); `<A-CR>`, `<A-Tab>` …
  local alt = inner:match "^[AaMm]%-(.+)$"
  if alt then
    if vim.fn.strchars(alt) == 1 then
      return alt > " " and "A-" .. alt or nil
    end
    local named = NAMES[alt:lower()]
    return named and named ~= "escape" and "A-" .. named or nil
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
  if name and (name:match "^C%-" or name:match "^A%-") then
    return ("<%s>"):format(name)
  end
  return key
end

--- The core's own keys a spec may hand to the plugin with `free_keys`: `p` (the preview toggle) and
--- `g` (the `gg` prefix; `G` stays).
M.FREEABLE = { "p", "g" }

--- Keys a table owns, a tree owns, and the extra ones the preview pane and the tab strip take.
M.RESERVED_BY_KIND = {
  list = M.RESERVED,
  table = { "j", "k", "g", "G", "/", "n", "N", "q", "s", "S", "<CR>", "<Esc>", "<C-d>", "<C-u>", "<Down>", "<Up>" },
  tree = {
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
  },
}
M.RESERVED_PREVIEW = { "p", "<C-f>", "<C-b>" }
--- A tab strip takes the digits (they pick a tab) and the brackets. A table or tree counts with digits.
M.RESERVED_TABS = { "[", "]", "1", "2", "3", "4", "5", "6", "7", "8", "9" }
M.RESERVED_COUNT = { "0", "1", "2", "3", "4", "5", "6", "7", "8", "9" }

local function matches(list, key, norm)
  for _, r in ipairs(list) do
    if r == key or (norm and M.to_tui(r) == norm) then
      return true
    end
  end
  return false
end

--- @param key string Neovim notation
--- @param multi boolean
--- @return boolean
function M.is_reserved(key, multi)
  return M.is_reserved_in(key, { kind = "list", multi = multi })
end

--- Whether a plugin key collides with the window's own keys.
--- @param key string Neovim notation
--- @param o { kind: string|nil, multi: boolean|nil, preview: boolean|nil, tabbed: boolean|nil }
--- @return boolean
function M.is_reserved_in(key, o)
  local norm = M.to_tui(key)
  local kind = o.kind or "list"
  -- a key the spec handed over (`free_keys`) is the plugin's
  for _, f in ipairs(o.free or {}) do
    if norm == f then
      return false
    end
  end
  if matches(M.RESERVED_BY_KIND[kind] or M.RESERVED, key, norm) then
    return true
  end
  if o.multi and norm == "space" then
    return true
  end
  if o.preview and matches(M.RESERVED_PREVIEW, key, norm) then
    return true
  end
  if kind ~= "list" and matches(M.RESERVED_COUNT, key, norm) then
    return true
  end
  return (o.tabbed and matches(M.RESERVED_TABS, key, norm)) or false
end

return M
