local argv = require("opentui.argv").argv

describe("argv", function()
  it("splits a subcommand string and sorts flags", function()
    eq({ "md", "view", "--file=a.md", "--title=A B" }, argv("md view", { title = "A B", file = "a.md" }))
  end)

  it("true is a bare flag, false and nil are dropped, numbers are stringified", function()
    eq(
      { "md", "view", "--no-legend", "--width=80" },
      argv({ "md", "view" }, { ["no-legend"] = true, refresh = false, width = 80 })
    )
  end)

  it("a list repeats the flag", function()
    eq({ "html2md", "--select=h1", "--select=p" }, argv("html2md", { select = { "h1", "p" } }))
  end)

  it("positionals come first, app args follow --", function()
    eq(
      { "run", "app.tsx", "--x", "--", "--foo", "bar" },
      argv("run", { _ = { "app.tsx" }, x = true, ["--"] = { "--foo", "bar" } })
    )
  end)

  it("keeps values that start with a dash attached to their flag", function()
    eq({ "md", "view", "--title=-x" }, argv("md view", { title = "-x" }))
  end)

  it("does not mutate a subcommand table", function()
    local sub = { "modules" }
    argv(sub, { json = true })
    eq({ "modules" }, sub)
  end)
end)
