// Contract test: the sample messages in fixtures/protocol_messages.json validate (or fail) against
// protocol.schema.json. tests/spec/protocol_spec.lua reads the same two files from the Lua side, so a
// field renamed on one side fails on the other.
import { describe, expect, test } from "bun:test";
import { readFileSync } from "node:fs";
import { join } from "node:path";
import { LUA_TO_TUI, PROTOCOL, TUI_TO_LUA } from "../src/lib/protocol.ts";
import { validate, validateMessage } from "./helpers/schema.ts";

const schema = JSON.parse(readFileSync(join(import.meta.dir, "../src/lib/protocol.schema.json"), "utf8"));
const fixtures = JSON.parse(readFileSync(join(import.meta.dir, "fixtures/protocol_messages.json"), "utf8")) as {
  messages: { name: string; valid: boolean; message: { name: string } }[];
  specs: { name: string; kind: string; valid: boolean; spec: unknown }[];
};

describe("protocol contract", () => {
  for (const f of fixtures.messages) {
    test(`${f.valid ? "accepts" : "rejects"}: ${f.name}`, () => {
      const errs = validateMessage(schema, f.message);
      if (f.valid) expect(errs).toEqual([]);
      else expect(errs.length).toBeGreaterThan(0);
    });
  }

  // The `mount` spec of each dialog kind has its own shape in the schema; the Lua side checks what
  // dialog.wire produces against the same entries (tests/spec/protocol_spec.lua).
  for (const f of fixtures.specs) {
    test(`${f.valid ? "accepts" : "rejects"} spec: ${f.name}`, () => {
      const errs = validate(schema, schema.specs[f.kind], f.spec, "$.spec");
      if (f.valid) expect(errs).toEqual([]);
      else expect(errs.length).toBeGreaterThan(0);
    });
  }

  test("the widget fixtures the frame tests draw are valid specs", () => {
    for (const [kind, file] of [
      ["confirm", "confirm_danger.json"],
      ["input", "input_demo.json"],
      ["form", "form_demo.json"],
    ] as const) {
      const spec = JSON.parse(readFileSync(join(import.meta.dir, "fixtures", file), "utf8"));
      expect(validate(schema, schema.specs[kind], spec, "$.spec")).toEqual([]);
    }
  });

  test("every spec kind has a valid and an invalid fixture", () => {
    for (const kind of Object.keys(schema.specs)) {
      expect(fixtures.specs.some((f) => f.kind === kind && f.valid)).toBe(true);
      expect(fixtures.specs.some((f) => f.kind === kind && !f.valid)).toBe(true);
    }
  });

  test("every message name in the schema has a valid fixture, and the TS name lists match the schema", () => {
    const names: string[] = Object.keys(schema.messages).sort();
    expect([...TUI_TO_LUA, ...LUA_TO_TUI].map(String).sort()).toEqual(names);
    expect([...(schema.directions.tui_to_lua as string[])].sort()).toEqual([...TUI_TO_LUA].map(String).sort());
    expect([...(schema.directions.lua_to_tui as string[])].sort()).toEqual([...LUA_TO_TUI].map(String).sort());
    const covered = new Set(fixtures.messages.filter((f) => f.valid).map((f) => f.message.name));
    expect([...covered].sort()).toEqual(names);
    expect(schema.protocol).toBe(PROTOCOL);
  });
});

describe("wave B contract", () => {
  const specFixtures: [string, string][] = [
    ["list", "list_preview.json"],
    ["table", "table_demo.json"],
    ["tree", "tree_demo.json"],
    ["tabs", "tabs_demo.json"],
  ];
  test("the widget fixtures the frame tests draw are valid specs", () => {
    for (const [kind, file] of specFixtures) {
      const spec = JSON.parse(readFileSync(join(import.meta.dir, "fixtures", file), "utf8"));
      expect(validate(schema, schema.specs[kind], spec, "$.spec")).toEqual([]);
    }
  });
  test("preview content and children patches are shaped by patchValues", () => {
    const ok = { row: "a", kind: "code", lines: ["x"], lang: "lua", title: "a.lua" };
    expect(validate(schema, schema.patchValues.preview, ok, "$.value")).toEqual([]);
    expect(validate(schema, schema.patchValues.preview, { row: "a", kind: "blob" }, "$.value").length).toBeGreaterThan(0);
    expect(validate(schema, schema.patchValues.children, { parent: "v", error: "timed out" }, "$.value")).toEqual([]);
  });
});
