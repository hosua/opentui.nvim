-- Where a ui.app window sits: `position` and `size`. Pure: an env table in, a rectangle out.
local placement = require "opentui.placement"

local ENV = { columns = 120, lines = 40, cmdheight = 1, laststatus = 3, showtabline = 0, tabpages = 1 }
-- usable height: 40 - 1 (cmdline) - 1 (statusline) = 38

describe("placement", function()
  it("names the positions", function()
    eq({ "center", "right", "left", "bottom", "full" }, placement.POSITIONS)
    eq(true, placement.valid "right")
    eq(false, placement.valid "top")
  end)

  it("right: against the right edge, full height, size is the width", function()
    local r = placement.rect("right", 50, ENV)
    eq({ row = 0, col = 120 - 50 - 2, width = 50, height = 36 }, r)
  end)

  it("left: against the left edge, full height", function()
    local r = placement.rect("left", 40, ENV)
    eq({ row = 0, col = 0, width = 40, height = 36 }, r)
  end)

  it("bottom: full width, size is the height, above the statusline", function()
    local r = placement.rect("bottom", 10, ENV)
    eq({ row = 38 - 10 - 2, col = 0, width = 118, height = 10 }, r)
  end)

  it("a size of 1 or less is a share of the editor, more is cells", function()
    eq(60, placement.rect("right", 0.5, ENV).width)
    eq(19, placement.rect("bottom", 0.5, ENV).height)
    eq(50, placement.rect("right", 50, ENV).width)
  end)

  it("no size: a side window takes 40% of the width, a bottom one 30% of the height", function()
    eq(48, placement.rect("right", nil, ENV).width)
    eq(11, placement.rect("bottom", nil, ENV).height)
  end)

  it("never smaller than the app minimum, never wider than the screen", function()
    local app = require "opentui.app"
    eq(app.MIN_WIDTH, placement.rect("right", 3, ENV).width)
    eq(app.MIN_HEIGHT, placement.rect("bottom", 2, ENV).height)
    eq(118, placement.rect("left", 500, ENV).width)
    eq(36, placement.rect("bottom", 500, ENV).height)
  end)

  it("a tabline pushes a side window down by one row and shortens it", function()
    local env = vim.tbl_extend("force", ENV, { showtabline = 2 })
    local r = placement.rect("right", 50, env)
    eq(1, r.row)
    eq(35, r.height)
    local b = placement.rect("bottom", 10, env)
    eq(1 + 37 - 10 - 2, b.row)
  end)

  it("full: the whole editor but one cell on every side, border included", function()
    eq({ row = 1, col = 1, width = 116, height = 34 }, placement.rect("full", nil, ENV))
    local tab = vim.tbl_extend("force", ENV, { showtabline = 2 })
    eq({ row = 2, col = 1, width = 116, height = 33 }, placement.rect("full", nil, tab))
  end)

  it("full: a small screen loses the margin, not the window", function()
    local tiny = vim.tbl_extend("force", ENV, { columns = 30, lines = 10 })
    eq({ row = 0, col = 0, width = 28, height = 6 }, placement.rect("full", nil, tiny))
  end)

  it("center has no rectangle here: the caller sizes it", function()
    eq(nil, placement.rect("center", 50, ENV))
  end)

  it("the axis of a position says which of width and height `size` means", function()
    eq("width", placement.axis "right")
    eq("width", placement.axis "left")
    eq("height", placement.axis "bottom")
    eq(nil, placement.axis "center")
  end)
end)
