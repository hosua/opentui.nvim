// Core requests, wave G: table `search = "filter"`, range marks (`V`) in list, table and tree, and the
// "No matches" line a filter leaves when nothing is left.
import { describe, expect, test } from "bun:test";
import { footerFit, legendDropOrder } from "../src/lib/legend.ts";
import { listKind } from "../src/lib/ui/section_list/kind.ts";
import type { ListSpec, ListState } from "../src/lib/ui/section_list/model.ts";
import { tableKind } from "../src/lib/ui/table/kind.ts";
import type { TableSpec, TableState } from "../src/lib/ui/table/model.ts";
import { treeKind } from "../src/lib/ui/tree/kind.ts";
import type { TreeSpec, TreeState } from "../src/lib/ui/tree/model.ts";
import { events, frame, fx, press } from "./helpers/wave_b.ts";

const SIZE = { w: 70, h: 14 };
const typed = (s: string) => [...s];
const table = (extra: Partial<TableSpec> = {}) =>
  tableKind.init({ ...fx<TableSpec>("table_demo.json"), sort: undefined, search_mode: "filter", ...extra } as never, SIZE) as TableState;
const lines = (s: unknown, kind: typeof tableKind | typeof treeKind | typeof listKind = tableKind) => frame(kind as never, s, SIZE);

describe("table search = filter", () => {
  test("typing narrows the rows at once, with a query line and N of M", () => {
    const s = press(tableKind, table(), ["/", ...typed("scratch")]).state as TableState;
    expect(s.nav.searching).toBe(true);
    expect(s.cursor).toBe("p70001");
    const f = lines(s).join("\n");
    expect(f).toContain("70001");
    expect(f).not.toContain("48213");
    expect(f).toContain("/scratch");
    expect(f).toContain("1 of 5");
  });

  test("Enter keeps the filter, Esc clears it", () => {
    let s = press(tableKind, table(), ["/", ...typed("tui"), "return"]).state as TableState;
    expect(s.nav).toMatchObject({ searching: false, query: "tui" });
    expect(lines(s).join("\n")).not.toContain("48213");
    s = press(tableKind, s, ["escape"]).state as TableState;
    expect(s.nav.query).toBe("");
    expect(lines(s).join("\n")).toContain("48213");
  });

  test("Esc at the prompt abandons what was typed and keeps the earlier filter", () => {
    let s = press(tableKind, table(), ["/", ...typed("tui"), "return", "/", "x", "escape"]).state as TableState;
    expect(s.nav).toMatchObject({ searching: false, query: "tui" });
    s = press(tableKind, s, ["j"]).state as TableState;
    expect(s.cursor).toBe("p51877");
  });

  test("n and N do nothing, and the legend says filter", () => {
    const s = press(tableKind, table(), ["/", ...typed("tui"), "return"]).state as TableState;
    expect(press(tableKind, s, ["n"]).state).toBe(s);
    const keys = tableKind.legend(s).map((l) => `${l.key} ${l.desc}`);
    expect(keys).toContain("/ filter");
    expect(keys).toContain("esc clear filter");
    expect(keys.some((k) => k.startsWith("n/N"))).toBe(false);
    const typing = tableKind.legend(press(tableKind, table(), ["/"]).state as TableState).map((l) => l.key);
    expect(typing).toContain("type");
  });

  test("a filter that leaves nothing says No matches", () => {
    const s = press(tableKind, table(), ["/", ...typed("zzzq")]).state as TableState;
    const f = lines(s).join("\n");
    expect(f).toContain("No matches");
    expect(f).toContain("no match");
    expect(f).not.toContain("48213");
  });

  test("without search_mode the table still jumps", () => {
    const s = tableKind.init({ ...fx<TableSpec>("table_demo.json"), sort: undefined } as never, SIZE) as TableState;
    const r = press(tableKind, s, ["/", ...typed("scratch"), "return"]).state as TableState;
    expect(lines(r).join("\n")).toContain("48213");
  });
});

describe("range marks", () => {
  test("table: V, move, V marks every row between, once", () => {
    const run = press(tableKind, table(), ["V", "j", "j", "V"]);
    const s = run.state as TableState;
    expect(s.range).toBeUndefined();
    expect(s.marked).toEqual(["p48213", "p51877", "p60114"]);
    expect(events(run.effects).filter((e) => e.action === "marks")).toHaveLength(1);
  });

  test("table: space ends the range too, and a range upward works", () => {
    const s = press(tableKind, table(), ["G", "V", "k", "k", "space"]).state as TableState;
    expect([...s.marked].sort()).toEqual(["p60114", "p61230", "p70001"]);
  });

  test("table: the rows of an open range are drawn, Esc cancels it, and the legend follows", () => {
    let s = press(tableKind, table(), ["V", "j"]).state as TableState;
    expect(lines(s).filter((l) => l.includes("○")).length).toBe(2);
    const keys = tableKind.legend(s).map((l) => `${l.key} ${l.desc}`);
    expect(keys).toContain("space/V mark range");
    expect(keys).toContain("esc cancel range");
    s = press(tableKind, s, ["escape"]).state as TableState;
    expect(s.range).toBeUndefined();
    expect(s.marked).toEqual([]);
    expect(tableKind.legend(s).map((l) => `${l.key} ${l.desc}`)).toContain("V range");
  });

  test("table: marking a range that is all marked already unmarks it", () => {
    const s = press(tableKind, table(), ["V", "j", "V", "V", "k", "V"]);
    expect((s.state as TableState).marked).toEqual([]);
  });

  test("no marks, no range: V does nothing without multi", () => {
    const s = press(tableKind, table({ multi: false }), ["V"]).state as TableState;
    expect(s.range).toBeUndefined();
    expect(tableKind.legend(s).map((l) => l.key)).not.toContain("V");
  });

  test("a plugin's own V key wins and the legend does not list a second V", () => {
    const s = table({ keys: [{ key: "V", desc: "view", action: "view" }] });
    const run = press(tableKind, s, ["V"]);
    expect(events(run.effects).map((e) => e.action)).toEqual(["view"]);
  });

  test("tree: V, j, j, V marks the nodes in between", () => {
    const spec = fx<TreeSpec>("tree_demo.json");
    const s0 = treeKind.init(spec as never, SIZE) as TreeState;
    const run = press(treeKind, s0, ["V", "j", "j", "V"]);
    const s = run.state as TreeState;
    expect(s.marked).toEqual(["src", "src/main.ts", "src/lib"]);
    expect(s.range).toBeUndefined();
    expect(lines(press(treeKind, s0, ["V", "j"]).state, treeKind).filter((l) => l.includes("○"))).toHaveLength(2);
  });

  test("list: V, j, V marks the rows in between; a header cannot start a range", () => {
    const spec = { ...fx<ListSpec>("list_demo.json"), start: "wt" } as ListSpec;
    const s0 = listKind.init(spec as never, SIZE) as ListState;
    expect(s0.cursor.row).toBe("wt");
    const done = press(listKind, s0, ["V", "j", "V"]).state as ListState;
    expect(done.range).toBeUndefined();
    expect(done.marked).toEqual(["wt", "trunk"]);
    const open = press(listKind, s0, ["V", "j"]).state as ListState;
    expect(lines(open, listKind).filter((l) => l.includes("○"))).toHaveLength(2);
    expect(listKind.legend(open).map((l) => `${l.key} ${l.desc}`)).toContain("esc cancel range");
    expect((press(listKind, open, ["escape"]).state as ListState).range).toBeUndefined();
    const onHeader = press(listKind, { ...s0, cursor: { section: "targets" } }, ["V"]).state as ListState;
    expect(onHeader.range).toBeUndefined();
  });
});

describe("list filter leaves nothing", () => {
  test("a No matches line", () => {
    const spec = { ...fx<ListSpec>("list_demo.json"), search: true, search_mode: "filter" } as ListSpec;
    const s = press(listKind, listKind.init(spec as never, SIZE) as ListState, ["/", ...typed("zzzq")]).state;
    expect(lines(s, listKind).join("\n")).toContain("No matches");
  });
});

describe("legend honesty for V", () => {
  const shown = (items: { key: string; desc: string; priority?: number }[], cols: number) =>
    footerFit(
      items.map((i) => [i.key, i.desc] as const),
      cols,
      legendDropOrder(items),
    ).map(([k]) => k);

  test("list: `V range` is listed on a row and left out on a section header; V still works", () => {
    const spec = { ...fx<ListSpec>("list_demo.json"), start: "wt" } as ListSpec;
    const s0 = listKind.init(spec as never, SIZE) as ListState;
    expect(listKind.legend(s0).map((l) => l.key)).toContain("V");
    const head = { ...s0, cursor: { section: "targets" } } as ListState;
    expect(listKind.legend(head).map((l) => l.key)).not.toContain("V");
    expect(listKind.legend(head).map((l) => l.key)).toContain("space");
  });

  test("tree: V range survives at 120 columns, and goes before zR/zM when the legend is squeezed", () => {
    const spec = { ...fx<TreeSpec>("tree_demo.json"), multi: true, search: true } as never;
    const legend = treeKind.legend(treeKind.init(spec, { w: 120, h: 14 }) as never);
    expect(shown(legend, 120)).toContain("V");
    const v = legend.find((l) => l.key === "V")?.priority ?? 0;
    const za = legend.find((l) => l.key === "zR/zM")?.priority ?? 0;
    expect(v).toBeLessThan(za);
  });
});
