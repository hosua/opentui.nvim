// Table: a cell of its own colour, rows that fold (tree order kept under sort), S to reverse, intro
// lines above the header, a patchable `empty`, and the legend for all of it.
import { describe, expect, test } from "bun:test";
import { rowText } from "../src/lib/rows.ts";
import { tableKind } from "../src/lib/ui/table/kind.ts";
import { bindings, initState, type TableSpec, type TableState, visible } from "../src/lib/ui/table/model.ts";
import { treeKind } from "../src/lib/ui/tree/kind.ts";
import type { TreeSpec } from "../src/lib/ui/tree/model.ts";
import { events, fx, press, theme } from "./helpers/wave_b.ts";

const COLS = [
  { id: "name", title: "name" },
  { id: "kind", title: "kind" },
  { id: "mem", title: "mem", align: "right" as const },
];
const row = (id: string, name: string, mem: number, extra: object = {}) => ({
  id,
  cells: { name, kind: "nvim", mem: `${mem} MB` },
  sort: { mem },
  ...extra,
});
const SPEC: TableSpec = {
  kind: "table",
  id: "procs",
  columns: COLS,
  multi: true,
  search: true,
  rows: [
    row("a", "alpha", 10, {
      expanded: true,
      children: [row("a1", "alpha-one", 5), row("a2", "alpha-two", 30), row("a3", "alpha-three", 1, { children: [row("a31", "deep", 2)] })],
    }),
    row("b", "beta", 90, { children: [row("b1", "beta-one", 7)] }),
    row("c", "gamma", 50),
  ],
};
const init = (s: TableSpec = SPEC, h = 14) => tableKind.init(s as never, { w: 70, h }) as TableState;
const order = (s: TableState) => visible(s).map((v) => v.row.id);
const lines = (s: TableState, w = 70, h = 14) => tableKind.render(s, { w, h }, theme).rows.map(rowText);
const tb = (s: TableState, keys: string[]) => press(tableKind, s, keys).state as TableState;

describe("a table whose rows fold", () => {
  test("rows start as the spec says: a row with `expanded` is open, the others closed", () => {
    expect(order(init())).toEqual(["a", "a1", "a2", "a3", "b", "c"]);
  });

  test("Tab and za fold the row; l opens, then steps in; h closes, then goes to the parent", () => {
    let s = tb(init(), ["tab"]);
    expect(order(s)).toEqual(["a", "b", "c"]);
    s = tb(s, ["tab"]);
    expect(order(s)).toEqual(["a", "a1", "a2", "a3", "b", "c"]);
    s = tb(s, ["z", "a"]);
    expect(order(s)).toEqual(["a", "b", "c"]);
    s = tb(s, ["l"]);
    expect(order(s)).toContain("a1");
    s = tb(s, ["l"]);
    expect(s.cursor).toBe("a1");
    s = tb(s, ["h"]);
    expect(s.cursor).toBe("a");
    s = tb(s, ["h"]);
    expect(order(s)).toEqual(["a", "b", "c"]);
  });

  test("closing a row with the cursor inside puts the cursor on it; zM and zR close and open every row", () => {
    let s = tb(init(), ["j", "j", "j"]); // a3
    expect(s.cursor).toBe("a3");
    s = tb(s, ["l", "j"]); // open a3, step to a31
    expect(s.cursor).toBe("a31");
    s = tb(s, ["z", "M"]);
    expect(order(s)).toEqual(["a", "b", "c"]);
    expect(s.cursor).toBe("a");
    s = tb(s, ["z", "R"]);
    expect(order(s)).toEqual(["a", "a1", "a2", "a3", "a31", "b", "b1", "c"]);
  });

  test("s sorts the siblings inside their parent: the tree order is kept", () => {
    // mem ascending is the 5th step: pid-less demo has name, kind, mem sortable → name:asc name:desc kind:asc kind:desc mem:asc
    let s = tb(init(), ["s", "s", "s", "s", "s"]);
    expect(s.sort).toEqual({ column: "mem", dir: "asc" });
    expect(order(s)).toEqual(["a", "a3", "a1", "a2", "c", "b"]);
    // top level: a(10) c(50) b(90); inside a: a3(1) a1(5) a2(30)
    s = tb(s, ["z", "R"]);
    expect(order(s)).toEqual(["a", "a3", "a31", "a1", "a2", "c", "b", "b1"]);
  });

  test("S flips a sort's direction", () => {
    let s = tb(init(), ["s", "s", "s", "s", "s", "z", "R"]);
    s = tb(s, ["S"]);
    expect(s.sort).toEqual({ column: "mem", dir: "desc" });
    expect(order(s)).toEqual(["b", "b1", "c", "a", "a2", "a1", "a3", "a31"]);
    s = tb(s, ["S"]);
    expect(s.sort?.dir).toBe("asc");
  });

  test("S with no sort reads the plugin's own order backwards, at every level; s drops it", () => {
    let s = tb(init(), ["S"]);
    expect(s.reverse).toBe(true);
    expect(order(s)).toEqual(["c", "b", "a", "a3", "a2", "a1"]);
    s = tb(s, ["S"]);
    expect(order(s)).toEqual(["a", "a1", "a2", "a3", "b", "c"]);
    s = tb(s, ["S", "s"]);
    expect(s.reverse).toBe(false);
  });

  test("the cursor stays on its row when a sort or S moves it", () => {
    const s = tb(init(), ["j", "j", "S"]);
    expect(s.cursor).toBe("a2");
  });

  test("marks, search and select work on a child row; the event names the real row", () => {
    const r = press(tableKind, init(), ["j", "space", "return"]);
    expect(events(r.effects).map((e) => [e.action, e.row, e.marked])).toEqual([
      ["marks", "a1", ["a1"]],
      ["select", "a1", ["a1"]],
    ]);
    const f = tb(init(), ["/", ..."deep", "return"]);
    expect(f.nav.notFound).toBe(true); // `deep` is inside a closed row: search covers what is on screen
    const g = tb(tb(init(), ["j", "j", "j", "l"]), ["/", ..."deep", "return"]);
    expect(g.cursor).toBe("a31");
  });

  test("the frame: chevrons, indent and the first column wide enough for them", () => {
    const f = lines(init());
    expect(f[1]).toMatch(/^ {2}[●· ]*\s*▾ alpha /);
    expect(f.join("\n")).toContain("    alpha-one");
    expect(f.join("\n")).toContain("  ▸ alpha-three");
    expect(f.join("\n")).toContain("▸ beta");
    for (const l of f) expect(Bun.stringWidth(l)).toBe(70);
  });

  test("a click on a chevron folds the row; one on its text only moves the cursor", () => {
    const s = init();
    const v = tableKind.render(s, { w: 70, h: 14 }, theme);
    // multi: lead is 4, so the chevron of `a` is at x = 4 and its row is line 1
    expect(v.hit(1, 4)).toMatchObject({ type: "click", row: "a", fold: true });
    expect(v.hit(1, 12)).toMatchObject({ type: "click", row: "a", fold: false });
    const r = tableKind.reduce(s, v.hit(1, 4) as never).state as TableState;
    expect(order(r)).toEqual(["a", "b", "c"]);
  });

  test("a rows patch keeps rows open, opens new `expanded` rows and keeps the cursor on its id", () => {
    let s = tb(init(), ["j", "j"]); // a2
    s = tableKind.reduce(s, {
      type: "patch",
      ops: [
        {
          path: "rows",
          value: [
            row("a", "alpha", 10, { children: [row("a2", "alpha-two", 31)] }),
            row("n", "new", 1, { expanded: true, children: [row("n1", "n-one", 1)] }),
          ],
        },
      ],
    }).state as TableState;
    expect(order(s)).toEqual(["a", "a2", "n", "n1"]);
    expect(s.cursor).toBe("a2");
  });

  test("a patch of `cursor` opens the rows above it", () => {
    let s = tb(init(), ["z", "M"]);
    s = tableKind.reduce(s, { type: "patch", ops: [{ path: "cursor", value: "a31" }] }).state as TableState;
    expect(s.cursor).toBe("a31");
    expect(order(s)).toContain("a3");
  });

  test("the fold keys and S are in the legend of a folding table only, S drops first", () => {
    const keys = (spec: TableSpec) => bindings(spec, false).binds.map((b) => b.label);
    expect(keys(SPEC)).toEqual(expect.arrayContaining(["l/h", "tab/za", "zR/zM", "S"]));
    expect(keys({ ...SPEC, rows: [row("x", "flat", 1)] })).not.toContain("tab/za");
    expect(keys({ ...SPEC, rows: [row("x", "flat", 1)] })).toContain("S");
    const items = tableKind.legend(init());
    expect(items.find((i) => i.key === "S")?.priority).toBeGreaterThanOrEqual(
      Math.max(...items.map((i) => i.priority ?? 0).filter((p) => p < 6)),
    );
  });
});

describe("a table: cell colours, intro, empty", () => {
  const spec = (extra: Partial<TableSpec> = {}): TableSpec => ({
    ...SPEC,
    rows: [row("a", "alpha", 10, { hl: "warn", cell_hl: { kind: "danger" } }), row("b", "beta", 20, { cell_hl: { kind: "ok" } })],
    ...extra,
  });
  const segsOf = (s: TableState, line: number) => tableKind.render(s, { w: 70, h: 10 }, theme).rows[line] ?? [];
  const fgOf = (segs: ReturnType<typeof segsOf>, text: string) => segs.find((g) => g.t.trim() === text)?.fg;

  test("a cell takes its own meaning; the other cells keep the row's", () => {
    const k = theme.tokens;
    const s = init(spec());
    const segs = segsOf(s, 2); // row b is not selected
    expect(fgOf(segs, "nvim")).toBe(k.ok);
    expect(fgOf(segs, "beta")).toBe(k.label);
    const a = segsOf(init(spec()), 1); // selected row: band, but a meaning keeps its colour where it reads
    expect(a.map((g) => g.t).join("")).toContain("alpha");
  });

  test("a row's own colour still reaches the cells that have none", () => {
    const k = theme.tokens;
    const s = tb(init(spec()), ["j"]); // cursor on b so a is plain
    const segs = segsOf(s, 1);
    expect(fgOf(segs, "alpha")).not.toBe(k.label);
    expect(fgOf(segs, "nvim")).toBe(k.danger);
  });

  test("a disabled row is dim all over, its own cell meaning included", () => {
    const s = init(spec({ rows: [row("a", "alpha", 10, { disabled: true, cell_hl: { kind: "danger" } }), row("b", "beta", 1)] }));
    const s2 = tb(s, ["j"]);
    expect(fgOf(segsOf(s2, 1), "nvim")).toBe(theme.tokens.dim);
  });

  test("intro lines sit above the header and are replaced by a patch", () => {
    let s = init(spec({ intro: ["3 processes", { segs: [{ t: "1 zombie", hl: "warn" }] }] }));
    let f = lines(s, 70, 12);
    expect(f[0]).toBe("  3 processes".padEnd(70));
    expect(f[1]?.trim()).toBe("1 zombie");
    expect(f[2]).toContain("name");
    expect(segsOf(s, 1).find((g) => g.t === "1 zombie")?.fg).toBe(theme.tokens.warn);
    expect(f.length).toBe(12);
    s = tableKind.reduce(s, { type: "patch", ops: [{ path: "intro", value: ["only"] }] }).state as TableState;
    f = lines(s, 70, 12);
    expect(f[0]?.trim()).toBe("only");
    expect(f[1]).toContain("name");
    s = tableKind.reduce(s, { type: "patch", ops: [{ path: "intro", value: null }] }).state as TableState;
    expect(lines(s, 70, 12)[0]).toContain("name");
  });

  test("a tall intro gives way: the table keeps three rows under its header", () => {
    const s = init(spec({ intro: ["1", "2", "3", "4", "5", "6", "7", "8"] }));
    const f = lines(s, 70, 8);
    expect(f.length).toBe(8);
    expect(f.join("\n")).toContain("name");
    expect(f.join("\n")).toContain("beta");
  });

  test("`empty` is patchable, for a table and a tree", () => {
    let s = init(spec({ rows: [], empty: "Nothing yet" }));
    expect(lines(s, 70, 6).join("\n")).toContain("Nothing yet");
    s = tableKind.reduce(s, { type: "patch", ops: [{ path: "empty", value: "No match for “x”" }] }).state as TableState;
    expect(lines(s, 70, 6).join("\n")).toContain("No match for “x”");
    s = tableKind.reduce(s, { type: "patch", ops: [{ path: "empty", value: null }] }).state as TableState;
    expect(lines(s, 70, 6).join("\n")).toContain("No rows");

    const tree = fx<TreeSpec>("tree_demo.json");
    let t = treeKind.init({ ...tree, rows: [] } as never, { w: 60, h: 6 });
    t = treeKind.reduce(t, { type: "patch", ops: [{ path: "empty", value: "Empty here" }] }).state;
    expect(treeKind.render(t, { w: 60, h: 6 }, theme).rows.map(rowText).join("\n")).toContain("Empty here");
  });

  test("a plain table is unchanged: no chevron column, no intro rows", () => {
    const f = lines(init(spec()), 70, 6);
    expect(f[0]).toContain("name");
    expect(f.join("\n")).not.toMatch(/[▸▾]/);
    expect(initState(spec()).reverse).toBe(false);
  });
});
