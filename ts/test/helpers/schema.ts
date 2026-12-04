// A tiny JSON-schema subset validator for protocol.schema.json: type, required, properties,
// additionalProperties, items, enum, const, minLength, minimum, anyOf, and `$ref` as a `#/` pointer.
// The Lua twin is tests/schema.lua; both read the same schema and the same fixtures.
type Schema = Record<string, unknown>;

const typeOf = (v: unknown): string => (v === null ? "null" : Array.isArray(v) ? "array" : Number.isInteger(v) ? "integer" : typeof v);

function resolve(root: Schema, ref: string): Schema {
  let cur: unknown = root;
  for (const part of ref.replace(/^#\//, "").split("/")) cur = (cur as Schema)[part];
  return cur as Schema;
}

/** Errors as `path: message` strings; empty when valid. */
export function validate(root: Schema, schema: Schema, value: unknown, path = "$"): string[] {
  if (typeof schema.$ref === "string") return validate(root, resolve(root, schema.$ref), value, path);
  if (Array.isArray(schema.anyOf)) {
    const tried = (schema.anyOf as Schema[]).map((alt) => validate(root, alt, value, path));
    return tried.some((e) => e.length === 0) ? [] : [`${path}: matches none of the alternatives (${tried.map((e) => e[0]).join("; ")})`];
  }
  const errs: string[] = [];
  const t = schema.type as string | undefined;
  if (t) {
    const actual = typeOf(value);
    const ok = actual === t || (t === "number" && actual === "integer");
    if (!ok) return [`${path}: expected ${t}, got ${actual}`];
  }
  if ("const" in schema && value !== schema.const) errs.push(`${path}: expected ${JSON.stringify(schema.const)}`);
  if (Array.isArray(schema.enum) && !schema.enum.includes(value)) errs.push(`${path}: not one of ${JSON.stringify(schema.enum)}`);
  if (typeof value === "string" && typeof schema.minLength === "number" && value.length < schema.minLength) errs.push(`${path}: too short`);
  if (typeof value === "number" && typeof schema.minimum === "number" && value < schema.minimum)
    errs.push(`${path}: below ${schema.minimum}`);
  if (t === "object" && value && typeof value === "object") {
    const obj = value as Record<string, unknown>;
    const props = (schema.properties ?? {}) as Record<string, Schema>;
    for (const r of (schema.required ?? []) as string[]) if (!(r in obj)) errs.push(`${path}.${r}: required`);
    for (const [k, v] of Object.entries(obj)) {
      if (props[k]) errs.push(...validate(root, props[k], v, `${path}.${k}`));
      else if (schema.additionalProperties === false) errs.push(`${path}.${k}: unknown field`);
    }
  }
  if (t === "array" && Array.isArray(value) && schema.items)
    for (const [i, v] of value.entries()) errs.push(...validate(root, schema.items as Schema, v, `${path}[${i}]`));
  return errs;
}

/** An envelope plus its payload against the schema of its message name. */
export function validateMessage(schema: Schema, msg: unknown): string[] {
  const errs = validate(schema, schema.envelope as Schema, msg, "$");
  if (errs.length > 0) return errs;
  const m = msg as { name: string; payload: unknown };
  const payload = (schema.messages as Record<string, Schema>)[m.name];
  if (!payload) return [`$.name: unknown message "${m.name}"`];
  return validate(schema, payload, m.payload, "$.payload");
}
