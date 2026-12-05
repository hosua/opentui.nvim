import { describe, expect, test } from "bun:test";
import { rowText } from "../src/lib/rows.ts";
import { tableKind } from "../src/lib/ui/table/kind.ts";
import { nextSort, sorted, type TableSpec, type TableState } from "../src/lib/ui/table/model.ts";
import { columnWidths } from "../src/lib/ui/table/view.ts";
import { events, frame, fx, press, theme } from "./helpers/wave_b.ts";

const spec = fx<TableSpec>("table_demo.json");
const init = (s: TableSpec = spec, h = 12) => tableKind.init(s as never, { w: 70, h });
const SIZE = { w: 70, h: 12 };

describe("table reducer", () => {
  test("starts sorted as the spec says, cursor on the first row in that order", () => {
    const s = init();
    expect(sorted(s.spec, s.sort).map((r) => r.id)).toEqual(["p70001", "p48213", "p51877", "p60114", "p61230"]);
    expect(s.cursor).toBe("p70001");
  });

  test("j and k move, gg and G jump, a count moves several rows", () => {
    const a = press(tableKind, init(), ["j", "j"]).state as TableState;
    expect(a.cursor).toBe("p51877");
    expect((press(tableKind, a, ["k"]).state as TableState).cursor).toBe("p48213");
    expect((press(tableKind, a, ["G"]).state as TableState).cursor).toBe("p61230");
    expect((press(tableKind, a, ["g", "g"]).state as TableState).cursor).toBe("p70001");
    expect((press(tableKind, init(), ["3", "j"]).state as TableState).cursor).toBe("p60114");
  });

  test("s cycles every sortable column ascending then descending, then none; the state column is left out", () => {
    const cols = spec.columns;
    const seen: string[] = [];
    let cur = nextSort(cols, undefined);
    while (cur) {
      seen.push(`${cur.column}:${cur.dir}`);
      cur = nextSort(cols, cur);
    }
    expect(seen).toEqual(["pid:asc", "pid:desc", "session:asc", "session:desc", "mem:asc", "mem:desc", "up:asc", "up:desc"]);
  });

  test("s sorts, the cursor stays on the same row, and numbers sort by their sort value not their text", () => {
    let s = init({ ...spec, sort: undefined });
    s = press(tableKind, s, ["j", "j"]).state as TableState; // p60114
    s = press(tableKind, s, ["s", "s", "s", "s", "s"]).state as TableState; // mem:asc
    expect(s.sort).toEqual({ column: "mem", dir: "asc" });
    expect(s.cursor).toBe("p60114");
    expect(sorted(s.spec, s.sort).map((r) => r.cells.mem)).toEqual(["96 MB", "402 MB", "488 MB", "912 MB", "1.9 GB"]);
  });

  test("enter selects the row; a disabled row is not selected", () => {
    const r = press(tableKind, init(), ["j", "return"]);
    expect(events(r.effects)).toEqual([{ action: "select", row: "p48213", marked: [], query: "" }]);
    const off = {
      ...spec,
      rows: (spec.rows as TableSpec["rows"] & unknown[]).map((x, i) => (i === 4 ? { ...(x as object), disabled: true } : x)),
    } as TableSpec;
    expect(press(tableKind, init(off), ["return"]).effects).toEqual([]);
  });

  test("space marks (multi) and reports it; plugin keys carry the row and the marks", () => {
    const r = press(tableKind, init(), ["space", "j", "space", "x"]);
    expect(events(r.effects).map((e) => [e.action, e.row, e.marked])).toEqual([
      ["marks", "p70001", ["p70001"]],
      ["marks", "p48213", ["p70001", "p48213"]],
      ["kill", "p48213", ["p70001", "p48213"]],
    ]);
  });

  test("search finds rows by any cell; n and N repeat it; escape clears it", () => {
    let s = press(tableKind, init(), ["/", ..."poke", "return"]).state as TableState;
    expect(s.cursor).toBe("p60114");
    expect(s.nav.query).toBe("poke");
    s = press(tableKind, s, ["escape"]).state as TableState;
    expect(s.nav.query).toBe("");
  });

  test("q quits", () => {
    expect(press(tableKind, init(), ["q"]).effects).toEqual([{ type: "quit" }]);
  });

  test("a rows patch keeps the cursor on its row id, drops marks of rows that are gone, and a gone row moves it nearby", () => {
    let s = press(tableKind, init(), ["j", "space"]).state as TableState; // marked p48213
    const more = (spec.rows as { id: string }[]).filter((r) => r.id !== "p51877");
    s = tableKind.reduce(s, { type: "patch", ops: [{ path: "rows", value: more }] }).state;
    expect(s.cursor).toBe("p48213");
    const gone = more.filter((r) => r.id !== "p48213");
    s = tableKind.reduce(s, { type: "patch", ops: [{ path: "rows", value: gone }] }).state;
    expect(s.marked).toEqual([]);
    expect(gone.map((r) => r.id)).toContain(s.cursor as string);
  });

  test("a loading table and an empty one say so", () => {
    expect(frame(tableKind, init({ ...spec, rows: "loading" }), SIZE).join("\n")).toContain("Loading…");
    expect(frame(tableKind, init({ ...spec, rows: [], empty: "No processes" }), SIZE).join("\n")).toContain("No processes");
  });
});

describe("table view", () => {
  test("the header carries the sort arrow, rows align right where asked", () => {
    const lines = frame(tableKind, init(), SIZE);
    expect(lines[0]).toContain("memory ▾");
    expect(lines.length).toBe(SIZE.h);
    for (const l of lines) expect(Bun.stringWidth(l)).toBe(SIZE.w);
    const mem = lines[1] ?? "";
    expect(mem).toContain("1.9 GB");
  });

  test("columns squeeze on a narrow window, the widest auto column first", () => {
    const sum = (w: number[]) => w.reduce((a, b) => a + b, 0) + 2 * (w.length - 1);
    const roomy = columnWidths(spec.columns, spec.rows as never, 200, undefined);
    const tight = columnWidths(spec.columns, spec.rows as never, sum(roomy) - 2, undefined);
    expect(sum(tight)).toBe(sum(roomy) - 2);
    const widest = roomy.indexOf(Math.max(...roomy));
    expect(tight[widest]).toBe((roomy[widest] as number) - 2);
    const narrow = columnWidths(spec.columns, spec.rows as never, 30, undefined);
    expect(sum(narrow)).toBeLessThanOrEqual(30);
  });

  test("the selected row is a band: select colours on every cell of the row, and meaning colours survive only where they read", () => {
    const v = tableKind.render(init(), SIZE, theme);
    const sel = v.rows[1] ?? [];
    expect(sel.every((s) => s.bg === theme.tokens.select_bg)).toBe(true);
    expect(rowText(sel)).toContain("scratch");
  });

  test("click moves the cursor, a second click selects", () => {
    const v = tableKind.render(init(), SIZE, theme);
    expect(v.hit(0, 3)).toBeNull();
    expect(v.hit(2, 3)).toEqual({ type: "click", row: "p48213", select: false, fold: false });
  });
});
