// Contract test: the sample messages in fixtures/protocol_messages.json validate (or fail) against
// protocol.schema.json. tests/spec/protocol_spec.lua reads the same two files from the Lua side, so a
// field renamed on one side fails on the other.
import { describe, expect, test } from "bun:test";
import { readFileSync } from "node:fs";
import { join } from "node:path";
import { LUA_TO_TUI, PROTOCOL, TUI_TO_LUA } from "../src/lib/protocol.ts";
import { validateMessage } from "./helpers/schema.ts";

const schema = JSON.parse(readFileSync(join(import.meta.dir, "../src/lib/protocol.schema.json"), "utf8"));
const fixtures = JSON.parse(readFileSync(join(import.meta.dir, "fixtures/protocol_messages.json"), "utf8")) as {
  messages: { name: string; valid: boolean; message: { name: string } }[];
};

describe("protocol contract", () => {
  for (const f of fixtures.messages) {
    test(`${f.valid ? "accepts" : "rejects"}: ${f.name}`, () => {
      const errs = validateMessage(schema, f.message);
      if (f.valid) expect(errs).toEqual([]);
      else expect(errs.length).toBeGreaterThan(0);
    });
  }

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
