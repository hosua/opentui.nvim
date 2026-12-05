--- The popup.nvim fallbacks of confirm, input and form (renderer = "popup", or no binary): a
--- confirm is popup.confirm in menu mode, an input is vim.ui.input (inputsecret for a secret), a
--- form is a popup.list_menu of its fields. Content parity with the TUI windows, and the same
--- callbacks. Every case runs without the binary.
local ui = require "opentui.ui"
local fallback = require "opentui.fallback"
local dialog = require "opentui.dialog"

local function press(win, keys)
  vim.api.nvim_set_current_win(win)
  vim.api.nvim_feedkeys(vim.keycode(keys), "x", false)
end

local function text_of(win)
  local buf = vim.api.nvim_win_get_buf(win)
  return table.concat(vim.api.nvim_buf_get_lines(buf, 0, -1, false), "\n")
end

local function confirm_spec(extra)
  return vim.tbl_extend("force", {
    id = "fb.confirm",
    title = "Discard changes",
    renderer = "popup",
    danger = true,
    lines = { "lua/mappings.lua", "This cannot be undone." },
    choices = { { key = "y", label = "discard" }, { key = "n", label = "keep", default = true } },
  }, extra or {})
end

describe("confirm fallback", function()
  it("shows the lines and every choice, starting on the default", function()
    local wins = #vim.api.nvim_list_wins()
    local h = ui.confirm(confirm_spec())
    ok(h:is_open())
    eq(wins + 1, #vim.api.nvim_list_wins())
    local text = text_of(h.fallback.win())
    for _, want in ipairs { "lua/mappings.lua", "This cannot be undone.", "discard", "keep" } do
      ok(text:find(want, 1, true), want .. " is in:\n" .. text)
    end
    -- a danger confirm carries the danger glyph in front of its title
    ok(vim.trim(vim.api.nvim_win_get_config(h.fallback.win()).title[1][1]):find("Discard changes$"))
    h:close()
    eq(wins, #vim.api.nvim_list_wins())
  end)

  it("a choice key answers with that key, once, and the window closes", function()
    local wins = #vim.api.nvim_list_wins()
    local got, closed = {}, nil
    local h = ui.confirm(confirm_spec {
      on_choice = function(key)
        got[#got + 1] = { key }
      end,
      on_close = function(r)
        closed = r
      end,
    })
    press(h.fallback.win(), "y")
    vim.wait(1000, function()
      return closed ~= nil
    end)
    eq({ { "y" } }, got)
    eq("select", closed)
    eq(false, h:is_open())
    eq(wins, #vim.api.nvim_list_wins())
    eq(nil, ui.open_lists["fb.confirm"])
  end)

  it("⏎ answers the selected choice, which starts on the default; j and k move", function()
    local got = {}
    local h = ui.confirm(confirm_spec {
      on_choice = function(key)
        got[#got + 1] = { key }
      end,
    })
    press(h.fallback.win(), "<CR>")
    vim.wait(1000, function()
      return #got > 0
    end)
    eq({ { "n" } }, got)
    local h2 = ui.confirm(confirm_spec {
      on_choice = function(key)
        got[#got + 1] = { key }
      end,
    })
    press(h2.fallback.win(), "k")
    press(h2.fallback.win(), "<CR>")
    vim.wait(1000, function()
      return #got > 1
    end)
    eq({ { "n" }, { "y" } }, got)
  end)

  it("Esc and q cancel: on_choice(nil) and reason quit", function()
    for _, key in ipairs { "<Esc>", "q" } do
      local got, closed = { "unset" }, nil
      local h = ui.confirm(confirm_spec {
        on_choice = function(k)
          got = { k }
        end,
        on_close = function(r)
          closed = r
        end,
      })
      press(h.fallback.win(), key)
      vim.wait(1000, function()
        return closed ~= nil
      end)
      eq({ nil }, got, key)
      eq("quit", closed, key)
    end
  end)

  it("h:close() before an answer is on_choice(nil) too", function()
    local got = { "unset" }
    local h = ui.confirm(confirm_spec {
      on_choice = function(k)
        got = { k }
      end,
    })
    h:close()
    eq({ nil }, got)
    eq(false, h:is_open())
  end)

  it("confirm.sync works through the popup and returns the key", function()
    local saved_ui = ui.has_ui
    ui.has_ui = function()
      return true
    end
    vim.defer_fn(function()
      local ok_, err = pcall(function()
        press(ui.open_lists["fb.confirm"].fallback.win(), "n")
      end)
      if not ok_ then
        -- Without this the blocked confirm.sync would wait for ever.
        vim.api.nvim_echo({ { "sync test: " .. tostring(err) } }, true, {})
        ui.open_lists["fb.confirm"]:close()
      end
    end, 20)
    local key = ui.confirm.sync(confirm_spec())
    ui.has_ui = saved_ui
    eq("n", key)
  end)

  it("parity: the popup's choices are the spec's, danger by the same rule as the TUI", function()
    local norm = dialog.normalize("confirm", confirm_spec())
    local h = ui.confirm(confirm_spec())
    local text = text_of(h.fallback.win())
    for _, c in ipairs(norm.choices) do
      ok(text:find(c.label, 1, true), c.label)
    end
    eq({ true, false }, { dialog.is_danger(norm, norm.choices[1]), dialog.is_danger(norm, norm.choices[2]) })
    h:close()
  end)
end)

describe("input fallback", function()
  local saved_input, saved_secret

  local function stub(fn)
    saved_input = vim.ui.input
    vim.ui.input = fn
  end

  local function restore()
    vim.ui.input = saved_input
    if saved_secret then
      fallback.secret_input = saved_secret
      saved_secret = nil
    end
  end

  local function input_spec(extra)
    return vim.tbl_extend("force", {
      id = "fb.input",
      title = "New branch",
      prompt = "Branch",
      default = "feature/",
      renderer = "popup",
    }, extra or {})
  end

  it("asks with vim.ui.input: the prompt and the default; on_submit gets the text", function()
    local asked, got = nil, nil
    stub(function(opts, cb)
      asked = opts
      cb "feature/x"
    end)
    local h = ui.input(input_spec {
      on_submit = function(t)
        got = t
      end,
    })
    ok(h:is_open())
    vim.wait(1000, function()
      return got ~= nil
    end)
    restore()
    eq("Branch: ", asked.prompt)
    eq("feature/", asked.default)
    eq("feature/x", got)
    eq(false, h:is_open())
  end)

  it("cancelling is on_submit(nil), reason quit", function()
    local got, closed = { "unset" }, nil
    stub(function(_, cb)
      cb(nil)
    end)
    ui.input(input_spec {
      on_submit = function(t)
        got = { t }
      end,
      on_close = function(r)
        closed = r
      end,
    })
    vim.wait(1000, function()
      return closed ~= nil
    end)
    restore()
    eq({ nil }, got)
    eq("quit", closed)
  end)

  it("validate runs on submit; a message asks again with the text kept, then accepts", function()
    local seen, got = {}, nil
    local notes = {}
    local notify = vim.notify
    vim.notify = function(m)
      notes[#notes + 1] = m
    end
    stub(function(opts, cb)
      seen[#seen + 1] = opts.default
      cb(#seen == 1 and "bad" or "good")
    end)
    ui.input(input_spec {
      validate = function(t)
        return t == "bad" and "that name is taken" or nil
      end,
      on_submit = function(t)
        got = t
      end,
    })
    vim.wait(1000, function()
      return got ~= nil
    end)
    restore()
    vim.notify = notify
    eq({ "feature/", "bad" }, seen)
    eq("good", got)
    ok(notes[1]:find "that name is taken", vim.inspect(notes))
  end)

  it("complete is wired as a customlist completion", function()
    local asked
    stub(function(opts, cb)
      asked = opts
      ok(opts.completion:find("customlist,v:lua.require'opentui.fallback'.complete_input", 1, true), opts.completion)
      eq({ "feature/a" }, fallback.complete_input "feature/")
      cb "x"
    end)
    local done = false
    ui.input(input_spec {
      complete = function(text)
        return text == "feature/" and { "feature/a" } or {}
      end,
      on_submit = function()
        done = true
      end,
    })
    vim.wait(1000, function()
      return done
    end)
    restore()
    ok(asked)
  end)

  it("a secret is read with inputsecret, and an empty answer is a cancel", function()
    saved_secret = fallback.secret_input
    local prompts = {}
    local answers = { "hunter2", "" }
    fallback.secret_input = function(prompt)
      prompts[#prompts + 1] = prompt
      return table.remove(answers, 1)
    end
    local got, got2 = nil, { "unset" }
    ui.input(input_spec {
      id = "fb.secret1",
      secret = true,
      on_submit = function(t)
        got = t
      end,
    })
    vim.wait(1000, function()
      return got ~= nil
    end)
    ui.input(input_spec {
      id = "fb.secret2",
      secret = true,
      on_submit = function(t)
        got2 = { t }
      end,
    })
    vim.wait(1000, function()
      return got2[1] ~= "unset"
    end)
    restore()
    eq("hunter2", got)
    eq({ nil }, got2)
    eq({ "Branch: ", "Branch: " }, prompts)
  end)
end)

describe("form fallback", function()
  local function form_spec(extra)
    return vim.tbl_extend("force", {
      id = "fb.form",
      title = "Settings",
      renderer = "popup",
      fields = {
        { id = "auto", label = "Autosave", type = "toggle", value = true },
        { id = "mode", label = "Mode", type = "choice", choices = { "fast", "safe", "paranoid" }, value = "safe" },
        { id = "retries", label = "Retries", type = "number", value = 3, min = 0, max = 10 },
        { id = "name", label = "Name", value = "opentui" },
      },
    }, extra or {})
  end

  it("lists every field with its value", function()
    local h = ui.form(form_spec())
    local text = text_of(h.fallback.win())
    for _, want in ipairs { "Autosave", "[x] on", "Mode", "‹ safe ›", "Retries", "3", "Name", "opentui" } do
      ok(text:find(want, 1, true), want .. " is in:\n" .. text)
    end
    h:close()
  end)

  it("⏎ flips a toggle and cycles a choice, reporting each change; the list redraws", function()
    local changes = {}
    local h = ui.form(form_spec {
      on_change = function(id, v)
        changes[#changes + 1] = { id, v }
      end,
    })
    press(h.fallback.win(), "<CR>")
    ok(text_of(h.fallback.win()):find("[ ] off", 1, true), text_of(h.fallback.win()))
    press(h.fallback.win(), "j")
    press(h.fallback.win(), "<CR>")
    ok(text_of(h.fallback.win()):find("‹ paranoid ›", 1, true), text_of(h.fallback.win()))
    eq({ { "auto", false }, { "mode", "paranoid" } }, changes)
    h:close()
  end)

  it("a text or number field asks with vim.ui.input; a number out of range is refused", function()
    local saved = vim.ui.input
    local answers = { "99", "7" }
    local notes = {}
    local notify = vim.notify
    vim.notify = function(m)
      notes[#notes + 1] = m
    end
    vim.ui.input = function(opts, cb)
      ok(opts.prompt:find "Retries", opts.prompt)
      cb(table.remove(answers, 1))
    end
    local changes = {}
    local h = ui.form(form_spec {
      on_change = function(id, v)
        changes[#changes + 1] = { id, v }
      end,
    })
    local win = h.fallback.win()
    press(win, "j")
    press(win, "j")
    press(h.fallback.win(), "<CR>")
    eq({}, changes)
    ok(notes[1]:find "Retries", vim.inspect(notes))
    press(h.fallback.win(), "<CR>")
    vim.ui.input = saved
    vim.notify = notify
    eq({ { "retries", 7 } }, changes)
    h:close()
  end)

  it("<C-s> submits every value and closes; q cancels without on_submit", function()
    local got, closed = nil, nil
    local h = ui.form(form_spec {
      on_submit = function(v)
        got = v
      end,
      on_close = function(r)
        closed = r
      end,
    })
    press(h.fallback.win(), "<CR>")
    press(h.fallback.win(), "<C-s>")
    eq({ auto = false, mode = "safe", retries = 3, name = "opentui" }, got)
    eq("select", closed)
    eq(false, h:is_open())

    local got2, closed2 = nil, nil
    local h2 = ui.form(form_spec {
      on_submit = function(v)
        got2 = v
      end,
      on_close = function(r)
        closed2 = r
      end,
    })
    press(h2.fallback.win(), "q")
    eq(nil, got2)
    eq("quit", closed2)
  end)

  it("h:update{ values } redraws the popup", function()
    local h = ui.form(form_spec())
    h:update { values = { auto = false } }
    ok(text_of(h.fallback.win()):find("[ ] off", 1, true), text_of(h.fallback.win()))
    h:close()
  end)
end)
