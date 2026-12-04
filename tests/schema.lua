--- The Lua twin of ts/test/helpers/schema.ts: a JSON-schema subset (type, required, properties,
--- additionalProperties, items, enum, const, minLength, minimum, anyOf, $ref as a `#/` pointer) and a
--- message validator over ts/src/lib/protocol.schema.json.
local M = {}

local function typeof(v)
  if v == vim.NIL then
    return "null"
  end
  local t = type(v)
  if t == "table" then
    return (next(v) ~= nil and vim.islist(v)) and "array" or (next(v) == nil and "empty" or "object")
  end
  if t == "number" then
    return v % 1 == 0 and "integer" or "number"
  end
  return t
end

local function resolve(root, ref)
  local cur = root
  for part in ref:gsub("^#/", ""):gmatch "[^/]+" do
    cur = cur[part]
  end
  return cur
end

--- @return string[] errors, empty when valid
function M.validate(root, schema, value, path)
  path = path or "$"
  if schema["$ref"] then
    return M.validate(root, resolve(root, schema["$ref"]), value, path)
  end
  if schema.anyOf then
    local firsts = {}
    for _, alt in ipairs(schema.anyOf) do
      local e = M.validate(root, alt, value, path)
      if #e == 0 then
        return {}
      end
      firsts[#firsts + 1] = e[1]
    end
    return { ("%s: matches none of the alternatives (%s)"):format(path, table.concat(firsts, "; ")) }
  end
  local errs = {}
  local t = schema.type
  local actual = typeof(value)
  if t then
    local ok = actual == t
      or (t == "number" and actual == "integer")
      or (actual == "empty" and (t == "object" or t == "array"))
    if not ok then
      return { ("%s: expected %s, got %s"):format(path, t, actual) }
    end
  end
  if schema.const ~= nil and value ~= schema.const then
    errs[#errs + 1] = ("%s: expected %s"):format(path, vim.inspect(schema.const))
  end
  if schema.enum and not vim.tbl_contains(schema.enum, value) then
    errs[#errs + 1] = path .. ": not in enum"
  end
  if type(value) == "string" and schema.minLength and #value < schema.minLength then
    errs[#errs + 1] = path .. ": too short"
  end
  if type(value) == "number" and schema.minimum and value < schema.minimum then
    errs[#errs + 1] = path .. ": below minimum"
  end
  if t == "object" and type(value) == "table" then
    for _, r in ipairs(schema.required or {}) do
      if value[r] == nil then
        errs[#errs + 1] = ("%s.%s: required"):format(path, r)
      end
    end
    for k, v in pairs(value) do
      local props = schema.properties or {}
      if props[k] then
        vim.list_extend(errs, M.validate(root, props[k], v, path .. "." .. k))
      elseif schema.additionalProperties == false then
        errs[#errs + 1] = ("%s.%s: unknown field"):format(path, k)
      end
    end
  end
  if t == "array" and type(value) == "table" and schema.items then
    for i, v in ipairs(value) do
      vim.list_extend(errs, M.validate(root, schema.items, v, ("%s[%d]"):format(path, i)))
    end
  end
  return errs
end

--- An envelope, then its payload against the schema of its name.
function M.validate_message(schema, msg)
  local errs = M.validate(schema, schema.envelope, msg, "$")
  if #errs > 0 then
    return errs
  end
  local payload = schema.messages[msg.name]
  if not payload then
    return { ("$.name: unknown message %q"):format(msg.name) }
  end
  return M.validate(schema, payload, msg.payload, "$.payload")
end

--- Read the schema and the shared fixtures from the TS side of the repo.
--- @param root string repo root
function M.load(root)
  local function read_json(path)
    local fh = assert(io.open(path, "r"))
    local text = fh:read "*a"
    fh:close()
    return vim.json.decode(text)
  end
  return read_json(root .. "/ts/src/lib/protocol.schema.json"),
    read_json(root .. "/ts/test/fixtures/protocol_messages.json")
end

return M
