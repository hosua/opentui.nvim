// Two fixes found by the formatter-picker builder: `start` (the row the cursor begins on) reaches the
// host, and a section header is drawn in the `section` token, not flattened into the label colour.
import { describe, expect, test } from "bun:test";
import { rowText } from "../src/lib/rows.ts";
import { initState, type ListSpec } from "../src/lib/ui/section_list/model.ts";
import { render } from "../src/lib/ui/section_list/view.ts";
import { fx, theme } from "./helpers/wave_b.ts";

const spec = fx<ListSpec>("list_demo.json");

describe("list start", () => {
  test("the cursor begins on the named row", () => {
    expect(initState({ ...spec, start: "k2" }).cursor).toEqual({ section: "keys", row: "k2" });
  });
  test("a collapsed section holding it is opened", () => {
    const s = initState({ ...spec, start: "a2" });
    expect(s.cursor).toEqual({ section: "old", row: "a2" });
    expect(s.collapsed.old).toBeUndefined();
  });
  test("an unknown id starts at the top, as before", () => {
    expect(initState({ ...spec, start: "nope" }).cursor).toEqual(initState(spec).cursor);
  });
});

describe("section header colours", () => {
  test("every header is drawn in the section token, bold, and rows keep the label colour", () => {
    const st = { ...initState(spec), cursor: { section: "keys", row: "k1" } };
    const view = render(st, { w: 80, h: 30 }, theme);
    const header = view.rows.find((r) => rowText(r).includes("Targets"));
    expect(header).toBeDefined();
    const title = header?.find((s) => s.t.includes("Targets"));
    expect(title?.fg).toBe(theme.tokens.section);
    expect(title?.bold).toBe(true);
    expect(header?.[0]?.fg).toBe(theme.tokens.section);
    const row = view.rows.find((r) => rowText(r).includes("working tree"));
    expect(row?.find((s) => s.t.includes("working tree"))?.fg).toBe(theme.tokens.label);
    expect(theme.tokens.section).not.toBe(theme.tokens.label);
  });
});
