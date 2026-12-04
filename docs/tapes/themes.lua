-- Palettes for the README tapes (fixtures, copied from the base46 themes of the same names), so
-- the hermetic nvim shows the window the way a themed config does. Set OPENTUI_THEME to a name
-- below; docs/tapes/init.lua applies it. Not used by the plugin.
local P = {
  catppuccin = {
    dark = true,
    bg = "#1E1D2D",
    float = "#191828",
    fg = "#bfc6d4",
    blue = "#89B4FA",
    cyan = "#89DCEB",
    grey = "#4e4d5d",
    red = "#F38BA8",
    yellow = "#FAE3B0",
    green = "#ABE9B3",
    sel = "#ABE9B3",
    seltext = "#1E1D2D",
    purple = "#CBA6F7",
    line = "#383747",
  },
  one_light = {
    dark = false,
    bg = "#fafafa",
    float = "#efeff0",
    fg = "#383a42",
    blue = "#4078f2",
    cyan = "#0b8ec6",
    grey = "#b0b0b1",
    red = "#d84a3d",
    yellow = "#c18401",
    green = "#50a14f",
    sel = "#5e5f65",
    seltext = "#fafafa",
    purple = "#a28dcd",
    line = "#e2e2e2",
  },
}

return function(name)
  local p = P[name]
  if not p then
    return
  end
  vim.o.background = p.dark and "dark" or "light"
  local set = function(g, v)
    vim.api.nvim_set_hl(0, g, v)
  end
  set("Normal", { fg = p.fg, bg = p.bg })
  set("NormalFloat", { bg = p.float })
  set("FloatBorder", { fg = p.blue })
  set("Title", { fg = p.blue })
  set("Comment", { fg = p.grey })
  set("Special", { fg = p.cyan })
  set("Constant", { fg = p.purple })
  set("PmenuSel", { fg = p.seltext, bg = p.sel })
  set("Search", { bg = p.yellow, fg = p.seltext })
  set("NonText", { fg = p.line })
  set("DiagnosticError", { fg = p.red })
  set("DiagnosticWarn", { fg = p.yellow })
  set("DiagnosticOk", { fg = p.green })
  set("DiagnosticInfo", { fg = p.cyan })
end
