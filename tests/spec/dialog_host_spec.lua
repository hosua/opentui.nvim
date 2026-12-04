--- The fake host for confirm, input and form: a scripted peer replays hello, event and closing
--- through the real `rpc.dispatch`, and records what Lua sends back. Covers the callbacks, the
--- answers Lua patches back (validation, completions), cancel, `confirm.sync`, the schema on every
--- message, and that teardown leaves nothing behind.
local ui = require "opentui.ui"
local rpc = require "opentui.rpc"
local session_mod = require "opentui.session"
local schema_lib = require "schema"
local fake = require "fake_host"
local root = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h:h:h")
local schema = schema_lib.load(root)

local function hello(rec, kind)
  local id = rec.opts.env.OPENTUI_NVIM_SESSION
  eq({ ok = true }, rec.peer(id, "hello", { protocol = 1, binary_version = "0.1.0", kind = kind or "host", chan = 5 }))
  eq({ ok = true }, rec.peer(id, "event", { action = "ready" }))
  return id
end

local function confirm_spec(extra)
  return vim.tbl_extend("force", {
    id = "t.confirm",
    title = "Discard",
    danger = true,
    lines = { "file.lua" },
    choices = { { key = "y", label = "discard" }, { key = "n", label = "keep", default = true } },
  }, extra or {})
end

local function patch_ops(rec)
  local p = rec.last "patch"
  return p and p.payload.ops
end

--- Wait until the notices Lua scheduled (a refused message is reported with vim.schedule) have
--- landed in this rig, so they cannot leak into the next spec's stub.
local function notices(rec, n)
  vim.wait(1000, function()
    return #rec.notices >= n
  end)
  eq(n, #rec.notices, vim.inspect(rec.notices))
end

local function valid(rec)
  for _, s in ipairs(rec.sent) do
    eq({}, schema_lib.validate_message(schema, s.env), s.env.name)
  end
end

describe("confirm over the fake host", function()
  it("mounts a confirm spec that is valid against the schema, with the danger title and no functions", function()
    local rec = fake.rig()
    ui.confirm(confirm_spec { on_choice = function() end })
    eq("Discard", rec.opts.title)
    eq(true, rec.opts.danger)
    local id = rec.opts.env.OPENTUI_NVIM_SESSION
    rec.peer(id, "hello", { protocol = 1, binary_version = "0.1.0", kind = "host", chan = 5 })
    local spec = rec.last("mount").payload.spec
    eq("confirm", spec.kind)
    eq(true, spec.has_on_choice)
    eq("y", spec.choices[1].key)
    ok(not vim.json.encode(spec):find "function")
    valid(rec)
    rec.done()
  end)

  it("a choice event calls on_choice(key) once, then closes the window with reason select", function()
    local before = fake.snapshot()
    local rec = fake.rig()
    local got, closed = {}, {}
    local h = ui.confirm(confirm_spec {
      on_choice = function(key)
        got[#got + 1] = key
      end,
      on_close = function(r)
        closed[#closed + 1] = r
      end,
    })
    local id = hello(rec)
    eq({ ok = true }, rec.peer(id, "event", { action = "choice", value = "y" }))
    eq({ "y" }, got)
    eq("select", rec.last("close").payload.reason)
    rec.peer(id, "event", { action = "choice", value = "n" })
    eq({ "y" }, got, "answered once")
    rec.peer(id, "closing", { reason = "select" })
    rec.exit(0)
    eq({ "select" }, closed)
    eq({ "y" }, got, "no cancel call after an answer")
    eq(false, h:is_open())
    rec.done()
    eq(before, fake.snapshot())
  end)

  it("Esc (closing with reason quit) is on_choice(nil)", function()
    local rec = fake.rig()
    local got, calls = nil, 0
    local closed
    ui.confirm(confirm_spec {
      on_choice = function(key)
        calls, got = calls + 1, key
      end,
      on_close = function(r)
        closed = r
      end,
    })
    local id = hello(rec)
    rec.peer(id, "closing", { reason = "quit" })
    rec.exit(0)
    eq({ 1, nil, "quit" }, { calls, got, closed })
    rec.done()
  end)

  it("a key that is not a choice is refused, and a throwing callback is a notice", function()
    local rec = fake.rig()
    local h = ui.confirm(confirm_spec {
      on_choice = function()
        error "boom"
      end,
    })
    local id = hello(rec)
    local r = rec.peer(id, "event", { action = "choice", value = "x" })
    eq(false, r.ok)
    ok(r.error:find "not a choice", r.error)
    eq(false, rec.peer(id, "event", { action = "other" }).ok)
    ok(h:is_open())
    rec.peer(id, "event", { action = "choice", value = "y" })
    notices(rec, 3)
    ok(rec.notices[3].msg:find "on_choice" and rec.notices[3].msg:find "boom", vim.inspect(rec.notices))
    rec.done()
  end)

  it("closing the handle before an answer is on_choice(nil) too; a replaced dialog never waits", function()
    local rec = fake.rig()
    local got = { "unset" }
    local h = ui.confirm(confirm_spec {
      on_choice = function(key)
        got = { key }
      end,
    })
    local first_exit = rec.exit
    ui.confirm(confirm_spec { title = "Other" })
    vim.wait(2000, function()
      return got[1] ~= "unset"
    end)
    eq({ nil }, got)
    eq(false, h:is_open())
    first_exit(0)
    rec.done()
  end)

  it("confirm.sync blocks until the answer and returns the key", function()
    local rec = fake.rig()
    vim.defer_fn(function()
      local id = hello(rec)
      rec.peer(id, "event", { action = "choice", value = "n" })
    end, 20)
    eq("n", ui.confirm.sync(confirm_spec()))
    rec.done()
  end)

  it("confirm.sync returns nil when the dialog is cancelled, and still runs the spec's own on_choice", function()
    local rec = fake.rig()
    local seen = { "unset" }
    vim.defer_fn(function()
      local id = hello(rec)
      rec.peer(id, "closing", { reason = "quit" })
      rec.exit(0)
    end, 20)
    eq(
      nil,
      ui.confirm.sync(confirm_spec {
        on_choice = function(k)
          seen = { k }
        end,
      })
    )
    eq({ nil }, seen)
    rec.done()
  end)

  it("confirm.sync raises on a bad spec before opening anything", function()
    local rec = fake.rig()
    local ok_, err = pcall(ui.confirm.sync, { choices = {} })
    eq(false, ok_)
    ok(err:find("choices: expected a non-empty list", 1, true), err)
    eq(0, rec.launched)
    rec.done()
  end)

  it("a title patch moves to the float; unknown patch fields raise", function()
    local rec = fake.rig()
    local h = ui.confirm(confirm_spec())
    hello(rec)
    h:update { title = "Renamed" }
    eq({ "Renamed" }, rec.titles)
    local ok_, err = pcall(h.update, h, { lines = {} })
    eq(false, ok_)
    ok(err:find("patch.lines: unknown field", 1, true), err)
    rec.done()
  end)
end)

describe("input over the fake host", function()
  local function input_spec(extra)
    return vim.tbl_extend(
      "force",
      { id = "t.input", title = "Name", prompt = "Branch", default = "feature/" },
      extra or {}
    )
  end

  it("mounts with has_validate and has_complete flags", function()
    local rec = fake.rig()
    ui.input(input_spec { validate = function() end, complete = function() end, on_submit = function() end })
    local id = rec.opts.env.OPENTUI_NVIM_SESSION
    rec.peer(id, "hello", { protocol = 1, binary_version = "0.1.0", kind = "host", chan = 5 })
    local spec = rec.last("mount").payload.spec
    eq(
      { "input", "feature/", true, true, true },
      { spec.kind, spec.default, spec.has_validate, spec.has_complete, spec.has_on_submit }
    )
    valid(rec)
    rec.done()
  end)

  it("a change event is validated: the answer is an error patch for that text", function()
    local rec = fake.rig()
    ui.input(input_spec {
      validate = function(text)
        if text:find " " then
          return "no spaces"
        end
      end,
    })
    local id = hello(rec)
    rec.peer(id, "event", { action = "change", value = "a b" })
    eq({ { path = "error", value = { text = "a b", message = "no spaces" } } }, patch_ops(rec))
    rec.peer(id, "event", { action = "change", value = "ab" })
    eq({ { path = "error", value = { text = "ab", message = "" } } }, patch_ops(rec))
    valid(rec)
    rec.done()
  end)

  it("a submit that fails validation does not answer or close; a good one does", function()
    local rec = fake.rig()
    local got = {}
    local h = ui.input(input_spec {
      validate = function(text)
        return text == "bad" and "that name is taken" or nil
      end,
      on_submit = function(text)
        got[#got + 1] = text
      end,
    })
    local id = hello(rec)
    rec.peer(id, "event", { action = "submit", value = "bad" })
    eq({}, got)
    eq({ { path = "error", value = { text = "bad", message = "that name is taken" } } }, patch_ops(rec))
    eq(nil, rec.last "close")
    ok(h:is_open())
    rec.peer(id, "event", { action = "submit", value = "good" })
    eq({ "good" }, got)
    eq("select", rec.last("close").payload.reason)
    rec.done()
  end)

  it("a validator that throws is a notice and does not block the submit", function()
    local rec = fake.rig()
    local got
    ui.input(input_spec {
      validate = function()
        error "oops"
      end,
      on_submit = function(t)
        got = t
      end,
    })
    local id = hello(rec)
    rec.peer(id, "event", { action = "submit", value = "x" })
    eq("x", got)
    notices(rec, 1)
    ok(rec.notices[1].msg:find "validate" and rec.notices[1].msg:find "oops", vim.inspect(rec.notices))
    rec.done()
  end)

  it("a complete event is answered with the candidates for that text, strings only", function()
    local rec = fake.rig()
    local asked
    ui.input(input_spec {
      complete = function(text)
        asked = text
        return { "feature/a", "feature/b", 5, "bad\nline" }
      end,
    })
    local id = hello(rec)
    rec.peer(id, "event", { action = "complete", value = "feature/" })
    eq("feature/", asked)
    eq(
      { { path = "completions", value = { base = "feature/", items = { "feature/a", "feature/b" } } } },
      patch_ops(rec)
    )
    valid(rec)
    rec.done()
  end)

  it("Esc is on_submit(nil), as vim.ui.input does", function()
    local rec = fake.rig()
    local calls = {}
    ui.input(input_spec {
      on_submit = function(t)
        calls[#calls + 1] = { t }
      end,
    })
    local id = hello(rec)
    rec.peer(id, "closing", { reason = "quit" })
    rec.exit(0)
    eq({ { nil } }, calls)
    eq(1, #calls)
    rec.done()
  end)

  it("a wrong payload is refused", function()
    local rec = fake.rig()
    ui.input(input_spec())
    local id = hello(rec)
    eq(false, rec.peer(id, "event", { action = "submit" }).ok)
    eq(false, rec.peer(id, "event", { action = "nope", value = "x" }).ok)
    notices(rec, 2)
    rec.done()
  end)
end)

describe("form over the fake host", function()
  local function form_spec(extra)
    return vim.tbl_extend("force", {
      id = "t.form",
      title = "Settings",
      fields = {
        { id = "auto", label = "Autosave", type = "toggle", value = true },
        { id = "mode", label = "Mode", type = "choice", choices = { "fast", "safe" }, value = "safe" },
        { id = "retries", label = "Retries", type = "number", value = 3, min = 0, max = 10 },
        { id = "name", label = "Name" },
      },
    }, extra or {})
  end

  it("mounts the fields with their values, valid against the schema", function()
    local rec = fake.rig()
    ui.form(form_spec { on_change = function() end })
    local id = rec.opts.env.OPENTUI_NVIM_SESSION
    rec.peer(id, "hello", { protocol = 1, binary_version = "0.1.0", kind = "host", chan = 5 })
    local spec = rec.last("mount").payload.spec
    eq("form", spec.kind)
    eq(4, #spec.fields)
    eq({ "retries", "number", 3 }, { spec.fields[3].id, spec.fields[3].type, spec.fields[3].value })
    eq(true, spec.has_on_change)
    valid(rec)
    rec.done()
  end)

  it("change events call on_change(id, value) with the right types", function()
    local rec = fake.rig()
    local seen = {}
    ui.form(form_spec {
      on_change = function(id, v)
        seen[#seen + 1] = { id, v }
      end,
    })
    local id = hello(rec)
    rec.peer(id, "event", { action = "change", row = "auto", value = false })
    rec.peer(id, "event", { action = "change", row = "retries", value = 7 })
    eq({ { "auto", false }, { "retries", 7 } }, seen)
    eq(false, rec.peer(id, "event", { action = "change", row = "nope", value = 1 }).ok)
    eq(false, rec.peer(id, "event", { action = "change", row = "retries", value = "7" }).ok)
    eq(false, rec.peer(id, "event", { action = "change", row = "retries", value = 99 }).ok)
    eq(false, rec.peer(id, "event", { action = "change", row = "mode", value = "slow" }).ok)
    eq(2, #seen)
    notices(rec, 4)
    rec.done()
  end)

  it("submit calls on_submit(values) once and closes with select; cancel does not call it", function()
    local rec = fake.rig()
    local got, closed = {}, {}
    ui.form(form_spec {
      on_submit = function(v)
        got[#got + 1] = v
      end,
      on_close = function(r)
        closed[#closed + 1] = r
      end,
    })
    local id = hello(rec)
    local values = { auto = false, mode = "fast", retries = 4, name = "x" }
    eq({ ok = true }, rec.peer(id, "event", { action = "submit", value = values }))
    eq({ values }, got)
    eq("select", rec.last("close").payload.reason)
    rec.peer(id, "closing", { reason = "select" })
    rec.exit(0)
    eq({ "select" }, closed)

    local got2 = {}
    ui.form(form_spec {
      on_submit = function(v)
        got2[#got2 + 1] = v
      end,
    })
    local id2 = hello(rec)
    rec.peer(id2, "closing", { reason = "quit" })
    rec.exit(0)
    eq({}, got2)
    rec.done()
  end)

  it("a submit with a missing or wrong value is refused and the form stays", function()
    local rec = fake.rig()
    local h = ui.form(form_spec { on_submit = function() end })
    local id = hello(rec)
    local r = rec.peer(id, "event", { action = "submit", value = { auto = true } })
    eq(false, r.ok)
    ok(r.error:find "values.mode: missing", r.error)
    ok(h:is_open())
    eq(nil, rec.last "close")
    notices(rec, 1)
    rec.done()
  end)

  it("h:update{ values } validates, patches the TUI and keeps the local copy current", function()
    local rec = fake.rig()
    local h = ui.form(form_spec())
    local id = hello(rec)
    h:update { values = { auto = false } }
    eq({ { path = "values", value = { auto = false } } }, patch_ops(rec))
    local ok_, err = pcall(h.update, h, { values = { retries = 50 } })
    eq(false, ok_)
    ok(err:find("patch.values.retries", 1, true), err)
    eq(false, h.norm.fields[1].value)
    rec.peer(id, "closing", { reason = "quit" })
    rec.exit(0)
    valid(rec)
    rec.done()
  end)

  it("tears down cleanly: no window, buffer, autocmd or session left", function()
    local before = fake.snapshot()
    local rec = fake.rig()
    local h = ui.form(form_spec())
    local id = hello(rec)
    h:close()
    rec.peer(id, "closing", { reason = "quit" })
    rec.exit(0)
    eq(false, h:is_open())
    eq(0, session_mod.count())
    rec.done()
    eq(before, fake.snapshot())
    ok(rpc)
  end)
end)
