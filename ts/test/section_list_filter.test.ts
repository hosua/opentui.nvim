// search = "filter": `/` narrows the list as you type, with a query line and a match count; the
// default search (jump) is untouched. Reducer, key table, legend and frame.
import { describe, expect, test } from "bun:test";
import { readFileSync } from "node:fs";
import { join } from "node:path";
import { rowText } from "../src/lib/rows.ts";
import { loadThemeFile } from "../src/lib/theme.ts";
import { bindings, FILTER_LEGEND, listLegend, SEARCH_LEGEND } from "../src/lib/ui/section_list/keytable.ts";
import { type Effect, filterCounts, initState, type ListSpec, type ListState, reduce, stops } from "../src/lib/ui/section_list/model.ts";
import { render } from "../src/lib/ui/section_list/view.ts";

const base = JSON.parse(readFileSync(join(import.meta.dir, "fixtures/list_demo.json"), "utf8")) as ListSpec;
const theme = loadThemeFile(join(import.meta.dir, "fixtures/theme_pinned.json"));
const filterSpec: ListSpec = { ...base, search_mode: "filter" };

function press(keys: string[], from: ListState) {
  let state = from;
  const effects: Effect[] = [];
  for (const key of keys) {
    const r = reduce(state, { type: "key", key });
    state = r.state;
    effects.push(...r.effects);
  }
  return { state, effects };
}
const typed = (s: string) => [...s];
const ids = (s: ListState) => stops(s).map((x) => (x.row ? x.row : `[${x.section}]`));
const frame = (s: ListState, w = 70, h = 20) => render(s, { w, h }, theme).rows.map(rowText);

describe("filter list", () => {
  test("typing narrows the list at once: only matching rows and the sections that keep one", () => {
    const { state } = press(["/", ...typed("work")], initState(filterSpec, 20));
    expect(state.nav.searching).toBe(true);
    expect(ids(state)).toEqual(["[targets]", "wt"]);
    expect(state.cursor).toEqual({ section: "targets", row: "wt" });
  });

  test("folded sections are searched and shown while filtering, and fold again after", () => {
    const folded: ListSpec = { ...filterSpec, sections: filterSpec.sections.map((s) => (s.id === "old" ? { ...s, collapsed: true } : s)) };
    let s = initState(folded, 20);
    expect(ids(s)).not.toContain("a1");
    s = press(["/", ...typed("older")], s).state;
    expect(ids(s)).toEqual(["[old]", "a2"]);
    s = press(["escape"], s).state;
    expect(ids(s)).not.toContain("a2");
  });

  test("the intro is hidden while a filter is on", () => {
    const s = press(["/", "w"], initState(filterSpec, 20)).state;
    expect(ids(s)).not.toContain("[intro]");
  });

  test("Enter keeps the filter and closes the prompt; Esc then clears it", () => {
    let s = press(["/", ...typed("work"), "return"], initState(filterSpec, 20)).state;
    expect(s.nav).toMatchObject({ searching: false, query: "work", input: "" });
    expect(ids(s)).toEqual(["[targets]", "wt"]);
    s = press(["escape"], s).state;
    expect(s.nav.query).toBe("");
    expect(ids(s).length).toBeGreaterThan(5);
    expect(s.cursor).toEqual({ section: "targets", row: "wt" });
  });

  test("Esc at the prompt abandons what was typed and brings back the kept filter", () => {
    let s = press(["/", ...typed("work"), "return", "/"], initState(filterSpec, 20)).state;
    expect(s.nav.input).toBe("work");
    s = press(["backspace", "backspace", "backspace", "backspace", ...typed("origin/m")], s).state;
    expect(ids(s)).toEqual(["[targets]", "trunk"]);
    s = press(["escape"], s).state;
    expect(s.nav).toMatchObject({ searching: false, query: "work" });
    expect(ids(s)).toEqual(["[targets]", "wt"]);
  });

  test("Backspace widens it again; an empty query shows everything", () => {
    let s = press(["/", "w", "o", "r", "k"], initState(filterSpec, 20)).state;
    s = press(["backspace", "backspace", "backspace", "backspace"], s).state;
    expect(s.nav.input).toBe("");
    expect(ids(s)).toContain("[intro]");
    expect(ids(s)).toContain("m4");
  });

  test("a query with no match leaves nothing to select; ⏎ then does nothing and backspace recovers", () => {
    let r = press(["/", ...typed("zzzq")], initState(filterSpec, 20));
    expect(ids(r.state)).toEqual([]);
    expect(filterCounts(r.state)).toEqual({ shown: 0, total: 12 });
    r = press(["return", "return"], r.state);
    expect(r.effects).toEqual([]);
    r = press(["/", "backspace", "backspace", "backspace", "backspace"], r.state);
    expect(ids(r.state).length).toBeGreaterThan(5);
    expect(r.state.cursor.section).not.toBe("");
  });

  test("↓ ↑ and C-n C-p move through the matches while typing; letters such as j and k are text", () => {
    let s = press(["/", "t"], initState(filterSpec, 20)).state;
    const first = s.cursor.row;
    s = press(["down"], s).state;
    expect(s.cursor.row).not.toBe(first);
    s = press(["C-p"], s).state;
    expect(s.cursor.row).toBe(first);
    s = press(["j"], s).state;
    expect(s.nav.input).toBe("tj");
  });

  test("selecting a filtered row reports the real row id, and marks keep working", () => {
    const r = press(["/", ...typed("origin/m"), "return", "space", "return"], initState(filterSpec, 20));
    const ev = r.effects.flatMap((e) => (e.type === "event" ? [e.event] : []));
    expect(ev.map((e) => e.action)).toEqual(["marks", "select"]);
    expect(ev[1]).toMatchObject({ row: "trunk", section: "targets", query: "origin/m", marked: ["trunk"] });
  });

  test("n and N do nothing in a filter list; a plain list still jumps", () => {
    const f = press(["/", ...typed("work"), "return", "n", "N"], initState(filterSpec, 20));
    expect(f.state.cursor).toEqual({ section: "targets", row: "wt" });
    const j = press(["/", ...typed("origin/m"), "return"], initState(base, 20)).state;
    expect(j.cursor).toEqual({ section: "targets", row: "trunk" });
    expect(ids(j).length).toBeGreaterThan(5); // jump mode keeps every row
  });

  test("patching rows while a filter is on keeps the cursor on its row and re-filters the new rows", () => {
    let s = press(["/", ...typed("target"), "return"], initState(filterSpec, 20)).state;
    s = reduce(s, {
      type: "patch",
      ops: [
        {
          path: "sections.targets.rows",
          value: [
            { id: "wt", label: "working tree" },
            { id: "x", label: "target x" },
          ],
        },
      ],
    }).state;
    expect(ids(s)).toContain("x");
    expect(ids(s)).not.toContain("wt");
  });
});

describe("filter list: legend, key table and frame", () => {
  test("the key table and the legend say filter, drop n/N and name Esc", () => {
    const names = (q: string) => bindings(filterSpec, q !== "").binds.map((b) => `${b.label} ${b.desc}`);
    expect(names("")).toContain("/ filter");
    expect(names("")).not.toContain("/ search");
    expect(names("x").join("|")).not.toContain("n/N");
    expect(names("x")).toContain("esc clear filter");
    expect(bindings(base, true).binds.map((b) => b.label)).toContain("n/N");
  });

  test("the prompt has its own legend", () => {
    const nav = { searching: true, query: "" };
    expect(listLegend(filterSpec, nav)).toBe(FILTER_LEGEND);
    expect(listLegend(base, nav)).toBe(SEARCH_LEGEND);
    for (const i of FILTER_LEGEND) expect(i.desc).not.toBe("");
    expect(FILTER_LEGEND.at(-1)?.priority).toBe(0);
  });

  test("every entry of the prompt's legend does something, and the keys that do something are listed", () => {
    const at = (keys: string[]) => press(["/", ...keys], initState(filterSpec, 20)).state;
    const start = at(["t"]);
    const did = (key: string) => JSON.stringify(press([key], start).state) !== JSON.stringify(start);
    expect(did("a")).toBe(true); // type
    expect(did("down")).toBe(true); // up/down
    expect(did("return")).toBe(true); // enter
    expect(did("escape")).toBe(true); // esc
    expect(did("C-n")).toBe(true); // alias of down, listed as up/down
    expect(did("C-d")).toBe(false); // nothing else does anything at the prompt
    expect(did("tab")).toBe(false);
  });

  test("the query line sits under the list with the count; the list shows only matches", () => {
    const s = press(["/", ...typed("work")], initState(filterSpec, 20)).state;
    const f = frame(s);
    expect(f.length).toBe(20);
    const last = f.at(-1) ?? "";
    expect(last.startsWith("/work")).toBe(true);
    expect(last.trimEnd().endsWith("1 of 12")).toBe(true);
    expect(f.join("\n")).toContain("working tree");
    expect(f.join("\n")).not.toContain("origin/main");
    for (const l of f) expect(Bun.stringWidth(l)).toBe(70);
  });

  test("a kept filter shows the query and count; a miss says no match", () => {
    let s = press(["/", ...typed("work"), "return"], initState(filterSpec, 20)).state;
    expect((frame(s).at(-1) ?? "").trimEnd()).toMatch(/^\/work\s+1 of 12$/);
    s = press(["/", "backspace", "backspace", "backspace", "backspace", ...typed("zzq"), "return"], s).state;
    expect((frame(s).at(-1) ?? "").trimEnd()).toMatch(/^\/zzq\s+no match$/);
  });

  test("a plain list has no count and no change in its status line", () => {
    const s = press(["/", ...typed("work"), "return"], initState(base, 20)).state;
    expect((frame(s).at(-1) ?? "").trimEnd()).toBe("/work  n/N next");
  });
});
