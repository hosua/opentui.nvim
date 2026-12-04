// Wave D, list: search jumps in multi lists and into folded sections.
import { describe, expect, test } from "bun:test";
import { type Effect, initState, type ListSpec, type ListState, reduce } from "../src/lib/ui/section_list/model.ts";
import { initState as tabsInit, reduce as tabsReduce } from "../src/lib/ui/tabs/model.ts";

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
const type = (q: string) => ["/", ...[...q], "return"];

const multi: ListSpec = {
  kind: "list",
  id: "cleanup",
  multi: true,
  search: true,
  sections: [
    {
      id: "here",
      title: "This project",
      rows: [
        { id: "a", label: "alpha" },
        { id: "b", label: "beta" },
      ],
    },
    {
      id: "other",
      title: "Other projects",
      collapsed: true,
      rows: [
        { id: "g", label: "gamma" },
        { id: "d", label: "delta" },
      ],
    },
  ],
};

describe("/ in a multi list", () => {
  test("jumps to the match, n and N repeat it, and marks survive", () => {
    let st = initState(multi, 20);
    st = press(["j", "space"], st).state; // mark alpha
    expect(st.marked).toEqual(["a"]);
    st = press(type("beta"), st).state;
    expect(st.cursor).toEqual({ section: "here", row: "b" });
    expect(st.marked).toEqual(["a"]);
    const again = press(["n"], st).state;
    expect(again.cursor).toEqual({ section: "here", row: "b" }); // the only match
  });

  test("a match inside a folded section opens it and lands on the row", () => {
    const st = press(type("gam"), initState(multi, 20)).state;
    expect(st.collapsed.other).toBeUndefined();
    expect(st.cursor).toEqual({ section: "other", row: "g" });
    expect(st.nav.notFound).toBe(false);
  });

  test("n walks across matches in every section, folded ones included", () => {
    let st = press(type("a"), initState(multi, 20)).state; // alpha, beta, gamma, delta all have an a
    const seen: string[] = [st.cursor.row ?? st.cursor.section];
    for (let i = 0; i < 4; i++) {
      st = press(["n"], st).state;
      seen.push(st.cursor.row ?? st.cursor.section);
    }
    expect(seen.slice(0, 5)).toEqual(["a", "b", "g", "d", "a"]);
    expect(st.collapsed.other).toBeUndefined();
  });

  test("no match: the cursor and the folds stay, and the status says so", () => {
    const st0 = initState(multi, 20);
    const st = press(type("zzz"), st0).state;
    expect(st.cursor).toEqual(st0.cursor);
    expect(st.collapsed).toEqual(st0.collapsed);
    expect(st.nav.notFound).toBe(true);
  });

  test("j/k still walk only what is on screen", () => {
    const st = press(["G"], initState(multi, 20)).state;
    expect(st.cursor).toEqual({ section: "other" }); // the folded section's header is the last stop
  });

  test("inside tabs the same search reaches the same row", () => {
    let t = tabsInit({ kind: "tabs", id: "t", tabs: [{ id: "c", title: "Cleanup", spec: multi }] } as never, { w: 60, h: 20 });
    for (const key of type("delta")) t = tabsReduce(t, { type: "key", key }).state;
    const kid = t.kids.c as ListState;
    expect(kid.cursor).toEqual({ section: "other", row: "d" });
    expect(kid.collapsed.other).toBeUndefined();
  });
});

import { kindFor } from "../src/lib/ui/kinds.ts";
import { fits, titleOf } from "../src/lib/ui/preview/model.ts";
import type { PvComposite } from "../src/lib/ui/preview/with_preview.ts";
// ---- preview pane: title from the row label, gives way in a narrow window ----
import { frame, press as kpress, theme } from "./helpers/wave_b.ts";

describe("preview pane", () => {
  const previewed = (rows: { id: string; label: string; hint?: string }[]): ListSpec & { preview: object } => ({
    kind: "list",
    id: "p",
    search: true,
    preview: { position: "right", has_on_preview: true },
    sections: [{ id: "s", title: "Sessions", rows }],
  });
  const ID = "%home%me%proj/livework";
  const spec = previewed([
    { id: ID, label: "livework" },
    { id: "b", label: "other" },
  ]);

  test("the title is the row's label, not its id, until the preview brings its own", () => {
    const kind = kindFor(spec);
    const st = kpress(kind, kind.init(spec as never, { w: 100, h: 20 }), ["j"]).state as PvComposite<ListState>;
    expect(st.pv.row).toBe(ID);
    expect(titleOf(st.pv)).toBe("livework");
    const text = frame(kind, st, { w: 100, h: 20 }).join("\n");
    expect(text).toContain("livework");
    expect(text).not.toContain("%home%");
    const titled = { ...st, pv: { ...st.pv, content: { row: ID, kind: "lines" as const, lines: ["x"], title: "the project" } } };
    expect(titleOf(titled.pv)).toBe("the project");
  });

  test("a pane below carries the label in its rule too", () => {
    const sp = { ...spec, preview: { position: "bottom", has_on_preview: true } };
    const kind = kindFor(sp);
    const st = kpress(kind, kind.init(sp as never, { w: 60, h: 24 }), ["j"]).state;
    const text = frame(kind, st, { w: 60, h: 24 }).join("\n");
    expect(text).toContain(" livework ");
    expect(text).not.toContain("%home%");
  });

  test("a table and a tree name the pane after their row too", () => {
    const table = {
      kind: "table",
      id: "t",
      columns: [
        { id: "name", title: "name" },
        { id: "pid", title: "pid" },
      ],
      rows: [{ id: "p1", cells: { name: "nvim", pid: "1" } }],
      preview: { position: "right", has_on_preview: true },
    };
    const tk = kindFor(table);
    const ts = tk.init(table as never, { w: 100, h: 12 }) as PvComposite<unknown>;
    expect(titleOf(ts.pv)).toBe("nvim");
    const tree = { kind: "tree", id: "tr", rows: [{ id: "n1", label: "src" }], preview: { position: "right", has_on_preview: true } };
    const rs = kindFor(tree).init(tree as never, { w: 100, h: 12 }) as PvComposite<unknown>;
    expect(titleOf(rs.pv)).toBe("src");
  });

  test("at 70 columns the pane gives way to a list that wants more, and p leaves the legend", () => {
    const wide = previewed([{ id: "a", label: "a session with a long name", hint: "3 loads, last 2 days ago" }]);
    const kind = kindFor(wide);
    const at70 = kind.init(wide as never, { w: 70, h: 20 }) as PvComposite<ListState>;
    expect(at70.pv.want).toBeGreaterThan(44);
    expect(fits(at70.pv.spec, at70.size, at70.pv.want)).toBe(false);
    const text = frame(kind, at70, { w: 70, h: 20 });
    // the list keeps all of its 70 columns: no pane rule inside the frame
    for (const l of text) expect(l.includes("│")).toBe(false);
    expect(text.join("\n")).toContain("3 loads, last 2 days ago");
    expect(kind.legend(at70).some((i) => i.key === "p")).toBe(false);
    // 120 columns have room for both
    const at120 = kind.init(wide as never, { w: 120, h: 20 });
    expect(frame(kind, at120, { w: 120, h: 20 }).some((l) => l.includes("│"))).toBe(true);
    expect(kind.legend(at120).some((i) => i.key === "p")).toBe(true);
  });

  test("a short list still gets its pane at 70 columns", () => {
    const short = previewed([{ id: "a", label: "alpha" }]);
    const kind = kindFor(short);
    const st = kind.init(short as never, { w: 70, h: 20 });
    expect(frame(kind, st, { w: 70, h: 20 }).some((l) => l.includes("│"))).toBe(true);
    expect(theme.tokens.bg).toBeTruthy();
  });
});

// ---- table: a column that takes the remaining width ----
import { columnWidths } from "../src/lib/ui/table/view.ts";

describe("table fill column", () => {
  const cols = [
    { id: "pid", title: "pid", align: "right" as const },
    { id: "cmd", title: "command", fill: true },
    { id: "mem", title: "mem", align: "right" as const },
  ];
  const rows = [
    { id: "1", cells: { pid: "12", cmd: "nvim --embed ".padEnd(70, "x"), mem: "4 MB" } },
    { id: "2", cells: { pid: "7", cmd: "bash", mem: "1 MB" } },
  ];

  test("on a wide terminal the fill column takes what is left, past the 40-cell cap", () => {
    const w = columnWidths(cols, rows, 120, undefined);
    expect(w[1]).toBeGreaterThan(40);
    expect(w.reduce((a, b) => a + b, 0) + 4).toBeLessThanOrEqual(120);
    // the other columns keep their content widths
    expect(w[0]).toBe(3);
    expect(w[2]).toBe(4);
  });

  test("with room to spare the row fills the width exactly", () => {
    const wide = columnWidths(cols, rows, 200, undefined);
    expect(wide.reduce((a, b) => a + b, 0) + 4).toBe(200);
  });

  test("narrow: the fill column gives way first and the others keep their width", () => {
    const w = columnWidths(cols, rows, 40, undefined);
    expect(w[0]).toBe(3);
    expect(w[2]).toBe(4);
    expect(w[1]).toBe(40 - 3 - 4 - 4);
  });

  test("without `fill` a long column stops at 40 as before", () => {
    const plain = cols.map((c) => ({ ...c, fill: undefined }));
    expect(columnWidths(plain, rows, 200, undefined)[1]).toBe(40);
  });

  test("a frame is as wide as the window and the command is not cut", () => {
    const spec = { kind: "table", id: "t", columns: cols, rows };
    const kind = kindFor(spec);
    const st = kind.init(spec as never, { w: 110, h: 8 });
    const lines = frame(kind, st, { w: 110, h: 8 });
    for (const l of lines) expect(Bun.stringWidth(l)).toBe(110);
    expect(lines.join("\n")).toContain("nvim --embed ".padEnd(70, "x"));
  });
});

// ---- review fixes: empty groups, tree ⏎ ----
import { legendOf } from "../src/lib/ui/section_list/keytable.ts";
import { stops } from "../src/lib/ui/section_list/model.ts";
import { bindings as treeBindings } from "../src/lib/ui/tree/model.ts";

describe("review fixes", () => {
  test("a group with no rows has no title and no stop", () => {
    const sp: ListSpec = {
      kind: "list",
      id: "g",
      sections: [
        {
          id: "s",
          title: "S",
          rows: [{ id: "a", label: "alpha" }],
          groups: [
            { id: "g1", title: "Empty", count: 0 },
            { id: "g2", title: "Full", count: 1 },
          ],
        },
      ],
    };
    const st = initState(sp, 20);
    expect(stops(st).map((x) => x.group ?? x.row ?? x.section)).toEqual(["s", "g2", "a"]);
    const text = frame(kindFor(sp), kindFor(sp).init(sp as never, { w: 40, h: 10 }), { w: 40, h: 10 }).join("\n");
    expect(text).not.toContain("Empty");
    expect(text).toContain("Full");
  });

  test("a tree lists ⏎ only with on_select, a description, or something to open", () => {
    const enter = (s: object) =>
      treeBindings({ kind: "tree", id: "t", ...s } as never, false).binds.find((b) => b.label === "enter" && !b.hidden);
    const leaf = [{ id: "a", label: "a" }];
    expect(enter({ rows: leaf, has_on_select: false })).toBeUndefined();
    expect(enter({ rows: leaf, has_on_select: true })?.desc).toBe("open");
    expect(enter({ rows: leaf })?.desc).toBe("open");
    expect(enter({ rows: [{ id: "d", label: "d", children: leaf }], has_on_select: false })?.desc).toBe("open");
    expect(enter({ rows: [{ id: "d", label: "d", lazy: true }], has_on_select: false })?.desc).toBe("open");
    expect(enter({ rows: leaf, has_on_select: false, select_desc: "edit" })?.desc).toBe("edit");
    expect(legendOf).toBeDefined();
  });
});
