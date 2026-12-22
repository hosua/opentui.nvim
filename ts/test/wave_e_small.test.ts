// The small requests of wave E: <A-x> keys, hide_count, free_keys (p, g), a preview pane that gives
// way before the body does, markdown and styled preview text, tabs added and removed at runtime.
import { describe, expect, test } from "bun:test";
import { fromNvimKey, keyLabel, keyName } from "../src/lib/keys.ts";
import { rowText } from "../src/lib/rows.ts";
import { windowKind } from "../src/lib/ui/kinds.ts";
import { markdownRows } from "../src/lib/ui/preview/markdown.ts";
import { fits, initPv, layout } from "../src/lib/ui/preview/model.ts";
import { listKind } from "../src/lib/ui/section_list/kind.ts";
import type { ListSpec, ListState } from "../src/lib/ui/section_list/model.ts";
import { tableKind } from "../src/lib/ui/table/kind.ts";
import type { TableSpec } from "../src/lib/ui/table/model.ts";
import type { TabsSpec } from "../src/lib/ui/tabs/model.ts";
import { treeKind } from "../src/lib/ui/tree/kind.ts";
import type { TreeSpec } from "../src/lib/ui/tree/model.ts";
import { events, frame, fx, press, theme } from "./helpers/wave_b.ts";

const list = fx<ListSpec>("list_demo.json");

describe("<A-x> keys", () => {
  test("fromNvimKey and keyName agree on Alt", () => {
    expect(fromNvimKey("<A-x>")).toBe("A-x");
    expect(fromNvimKey("<M-x>")).toBe("A-x");
    expect(fromNvimKey("<A-X>")).toBe("A-X");
    expect(fromNvimKey("<A-CR>")).toBe("A-return");
    expect(fromNvimKey("<A-Esc>")).toBeNull();
    expect(fromNvimKey("<A-Bogus>")).toBeNull();
    expect(keyName({ name: "x", sequence: "\x1bx", meta: true })).toBe("A-x");
  });

  test("labels read A-x, with icons for named keys", () => {
    expect(keyLabel("<A-x>")).toBe("A-x");
    expect(keyLabel("<A-CR>")).toBe("A-⏎");
    expect(keyLabel("<C-x>")).toBe("<C-x>");
  });

  test("a plugin key on <A-x> runs, is in the legend, in a list, a table and a tree", () => {
    const keys = [{ key: "<A-x>", desc: "extra", action: "extra" }];
    const l = listKind.init({ ...list, keys } as never, { w: 70, h: 20 });
    expect(listKind.legend(l).map((i) => i.key)).toContain("A-x");
    expect(events(press(listKind, l, ["A-x"]).effects).map((e) => e.action)).toEqual(["extra"]);
    const t = tableKind.init({ ...fx<TableSpec>("table_demo.json"), keys } as never, { w: 70, h: 12 });
    expect(events(press(tableKind, t, ["A-x"]).effects).map((e) => e.action)).toEqual(["extra"]);
    const tr = treeKind.init({ ...fx<TreeSpec>("tree_demo.json"), keys } as never, { w: 60, h: 12 });
    expect(events(press(treeKind, tr, ["A-x"]).effects).map((e) => e.action)).toEqual(["extra"]);
    expect(treeKind.legend(tr).map((i) => i.key)).toContain("A-x");
  });
});

describe("hide_count", () => {
  test("a section with hide_count has no (N); the others keep it", () => {
    const spec: ListSpec = { ...list, sections: list.sections.map((s) => (s.id === "targets" ? { ...s, hide_count: true } : s)) };
    const s = listKind.init(spec as never, { w: 70, h: 24 });
    const f = frame(listKind, s, { w: 70, h: 24 }).join("\n");
    expect(f).toMatch(/targets/i);
    expect(f).not.toMatch(/Targets? *\(3\)/i);
    expect(f).toMatch(/\(3\)/); // keys has 3 rows and keeps its count
  });
});

describe("free_keys", () => {
  const free = (keys: string[], extra: object = {}) => ({ ...list, free_keys: keys, ...extra }) as never;

  test("g handed to the plugin: it fires the plugin's key, gg is gone, G stays, the legend says G last", () => {
    const keys = [{ key: "g", desc: "goto", action: "goto" }];
    let s = listKind.init(free(["g"], { keys }), { w: 70, h: 20 }) as ListState;
    const r = press(listKind, s, ["j", "j", "g"]);
    expect(events(r.effects).map((e) => e.action)).toEqual(["goto"]);
    s = press(listKind, s, ["g", "g"]).state as ListState;
    expect(s.cursor).toEqual({ section: "intro" });
    const labels = listKind.legend(listKind.init(free(["g"], { keys }), { w: 70, h: 20 })).map((i) => i.key);
    expect(labels).toContain("G/Home/End");
    expect(labels).not.toContain("gg/G/Home/End");
  });

  test("g stays the core's when not freed", () => {
    const s = listKind.init(list as never, { w: 70, h: 20 });
    expect((press(listKind, press(listKind, s, ["j", "j"]).state, ["g", "g"]).state as ListState).cursor).toEqual({ section: "intro" });
  });

  test("table and tree free g the same way", () => {
    const keys = [{ key: "g", desc: "goto", action: "goto" }];
    const t = tableKind.init({ ...fx<TableSpec>("table_demo.json"), keys, free_keys: ["g"] } as never, { w: 70, h: 12 });
    expect(events(press(tableKind, t, ["g"]).effects).map((e) => e.action)).toEqual(["goto"]);
    const tr = treeKind.init({ ...fx<TreeSpec>("tree_demo.json"), keys, free_keys: ["g"] } as never, { w: 60, h: 12 });
    expect(events(press(treeKind, tr, ["g"]).effects).map((e) => e.action)).toEqual(["goto"]);
  });

  test("<Tab> handed to the plugin: the plugin's key fires, the fold stays on za, the legend says za", () => {
    const keys = [{ key: "<Tab>", desc: "scope", action: "scope" }];
    const tr = treeKind.init({ ...fx<TreeSpec>("tree_demo.json"), keys, free_keys: ["<Tab>"] } as never, { w: 80, h: 12 });
    expect(events(press(treeKind, tr, ["tab"]).effects).map((e) => e.action)).toEqual(["scope"]);
    const labels = treeKind.legend(tr).map((i) => i.key);
    expect(labels).toContain("za");
    expect(labels).not.toContain("tab/za");
    const t = tableKind.init({ ...fx<TableSpec>("table_demo.json"), keys, free_keys: ["<Tab>"] } as never, { w: 80, h: 12 });
    expect(events(press(tableKind, t, ["tab"]).effects).map((e) => e.action)).toEqual(["scope"]);
    const plain = treeKind.init(fx<TreeSpec>("tree_demo.json") as never, { w: 80, h: 12 });
    expect(treeKind.legend(plain).map((i) => i.key)).toContain("tab/za");
  });

  test("p handed to the plugin: the pane has no toggle and no legend entry for it, the plugin's p works", () => {
    const keys = [{ key: "p", desc: "pause", action: "pause" }];
    const spec = { ...fx<TableSpec>("table_demo.json"), keys, preview: { position: "right", has_on_preview: true }, free_keys: ["p"] };
    const k = windowKind(spec as never);
    const w = k.init(spec as never, { w: 100, h: 14 });
    const legend = k.legend(w as never);
    expect(legend.filter((i) => i.key === "p").map((i) => i.desc)).toEqual(["pause"]);
    expect(events(press(k, w, ["p"]).effects).map((e) => e.action)).toEqual(["pause"]);
    // the pane is still drawn
    expect(frame(k, w, { w: 100, h: 14 }).join("\n")).toContain("│");
  });

  test("p stays the pane's toggle when not freed", () => {
    const spec = { ...fx<TableSpec>("table_demo.json"), preview: { position: "right", has_on_preview: true } };
    const k = windowKind(spec as never);
    const w = k.init(spec as never, { w: 100, h: 14 });
    expect(k.legend(w as never).some((i) => i.key === "p" && i.desc === "preview")).toBe(true);
  });
});

describe("a preview pane that gives way before the body does", () => {
  const spec = (body_first?: boolean) => ({ position: "right" as const, body_first });
  test("with body_first the pane goes as soon as the body's own width would not fit; without it the cap keeps the pane", () => {
    const want = 90;
    expect(fits(spec(), { w: 100, h: 20 }, want)).toBe(true); // capped at 56
    expect(fits(spec(true), { w: 100, h: 20 }, want)).toBe(false); // 90 + 26 + 1 > 100
    expect(fits(spec(true), { w: 120, h: 20 }, want)).toBe(true);
  });

  test("it is decided on the current size, so a resize brings the pane back", () => {
    const pv = { ...initPv(spec(true)), want: 90 };
    expect(layout(pv, { w: 100, h: 20 }).pane).toBeUndefined();
    const wide = layout(pv, { w: 130, h: 20 });
    expect(wide.pane).toBeDefined();
    expect(wide.inner.w).toBeGreaterThanOrEqual(90);
  });

  test("the legend loses p and the scroll keys when the pane is gone", () => {
    const t = { ...fx<TableSpec>("table_demo.json"), preview: { position: "right", has_on_preview: true, body_first: true } };
    const k = windowKind(t as never);
    const narrow = k.init(t as never, { w: 40, h: 14 });
    expect(k.legend(narrow as never).some((i) => i.key === "p")).toBe(false);
  });
});

describe("markdown and styled preview text", () => {
  const k = theme.tokens;
  const text = (rows: ReturnType<typeof markdownRows>) => rows.map(rowText);

  test("headings, bold, code, links, lists and quotes are coloured by meaning; the text is kept", () => {
    const src = ["# Title", "plain **bold** and `code` and [a link](http://x)", "- item one", "1. second", "> quoted", "---"];
    const rows = markdownRows(src, k);
    expect(text(rows)).toEqual(["# Title", "plain bold and code and a link", "- item one", "1. second", "> quoted", "---"]);
    expect(rows[0]?.find((s) => s.t === "Title")).toMatchObject({ fg: k.section, bold: true });
    expect(rows[1]?.find((s) => s.t === "bold")).toMatchObject({ bold: true });
    expect(rows[1]?.find((s) => s.t === "code")?.fg).toBe(k.match);
    expect(rows[1]?.find((s) => s.t === "a link")).toMatchObject({ fg: k.info, underline: true });
    expect(rows[2]?.find((s) => s.t === "-")?.fg).toBe(k.bullet);
    expect(rows[4]?.find((s) => s.t === "quoted")?.fg).toBe(k.desc);
  });

  test("a fenced block keeps its lines, and is coloured by its language", () => {
    const rows = markdownRows(["text", "```lua", "local x = 1 -- n", "```", "after"], k);
    expect(text(rows)).toEqual(["text", "```lua", "local x = 1 -- n", "```", "after"]);
    expect(rows[2]?.some((s) => s.fg !== k.desc)).toBe(true);
    expect(rows[4]?.[0]?.fg).toBe(k.fg);
  });

  test("an unclosed fence does not swallow the rest into the wrong row count", () => {
    const rows = markdownRows(["```", "a", "b"], k);
    expect(rows.length).toBe(3);
  });

  test("the pane draws markdown and styled content", () => {
    const spec = { ...list, preview: { position: "bottom", has_on_preview: true } };
    const kind = windowKind(spec as never);
    let w = press(kind, kind.init(spec as never, { w: 60, h: 20 }), ["j", "j"]).state;
    const row = (w as { s: { pv: { row?: string } } }).s.pv.row as string;
    w = kind.reduce(w, {
      type: "patch",
      ops: [{ path: "preview", value: { row, kind: "markdown", lines: ["# Hello", "some **bold**"] } }],
    }).state;
    let f = frame(kind, w, { w: 60, h: 20 }).join("\n");
    expect(f).toContain("# Hello");
    expect(f).toContain("some bold");
    w = kind.reduce(w, {
      type: "patch",
      ops: [
        {
          path: "preview",
          value: { row, kind: "styled", segs: [[{ t: "deleted ", hl: "danger" }, { t: "cwd" }], [{ t: "ok", hl: "ok" }]] },
        },
      ],
    }).state;
    f = frame(kind, w, { w: 60, h: 20 }).join("\n");
    expect(f).toContain("deleted cwd");
    expect(f).not.toContain("# Hello");
    const rows = kind.render(w as never, { w: 60, h: 20 }, theme).rows;
    const line = rows.find((r) => rowText(r).includes("deleted cwd"));
    expect(line?.find((s) => s.t.startsWith("deleted"))?.fg).toBe(k.danger);
  });
});

describe("tabs added and removed at runtime", () => {
  const tabs = fx<TabsSpec>("tabs_demo.json");
  const kind = windowKind(tabs as never);
  const SIZE = { w: 80, h: 20 };
  type W = { s: { active: string; spec: TabsSpec; kids: Record<string, unknown> } };
  const st = (w: unknown) => (w as W).s;
  const newTab = { id: "extra", title: "Extra", spec: { kind: "tree", id: "extra", rows: [{ id: "n1", label: "node one" }] } };
  const patch = (w: unknown, ops: { path: string; value: unknown }[]) => kind.reduce(w as never, { type: "patch", ops }).state;

  test("an added tab joins the strip, takes its number and keeps its own state", () => {
    let w = kind.init(tabs as never, SIZE);
    w = patch(w, [{ path: "tab_add", value: { tab: newTab } }]);
    expect(
      st(w)
        .spec.tabs.map((t) => t.id)
        .at(-1),
    ).toBe("extra");
    expect(frame(kind, w, SIZE)[0]).toContain("4 Extra");
    w = press(kind, w, ["4"]).state;
    expect(st(w).active).toBe("extra");
    expect(frame(kind, w, SIZE).join("\n")).toContain("node one");
  });

  test("index puts it in place and numbers move; the legend counts the tabs", () => {
    let w = kind.init(tabs as never, SIZE);
    w = patch(w, [{ path: "tab_add", value: { tab: newTab, index: 1 } }]);
    expect(st(w).spec.tabs[0]?.id).toBe("extra");
    expect(frame(kind, w, SIZE)[0]).toMatch(/1 Extra/);
    expect(kind.legend(w as never).some((i) => i.key === "1-4")).toBe(true);
  });

  test("a tab that is already there is not added twice", () => {
    let w = kind.init(tabs as never, SIZE);
    w = patch(w, [{ path: "tab_add", value: { tab: { ...newTab, id: "sessions" } } }]);
    expect(st(w).spec.tabs.length).toBe(3);
  });

  test("removing a tab drops it and its state; the active one hands over to its right neighbour, else its left", () => {
    let w = kind.init(tabs as never, SIZE);
    w = press(kind, w, ["2"]).state; // processes
    w = patch(w, [{ path: "tab_remove", value: "processes" }]);
    expect(st(w).spec.tabs.map((t) => t.id)).toEqual(["sessions", "cleanup"]);
    expect(st(w).active).toBe("cleanup");
    expect(st(w).kids.processes).toBeUndefined();
    w = patch(w, [{ path: "tab_remove", value: "cleanup" }]);
    expect(st(w).active).toBe("sessions");
    expect(kind.legend(w as never).some((i) => i.key.startsWith("1-"))).toBe(false); // one tab: no strip keys
  });

  test("removing an inactive tab leaves the active one; the last tab cannot go; no tab event is sent", () => {
    let w = kind.init(tabs as never, SIZE);
    w = patch(w, [{ path: "tab_remove", value: "cleanup" }]);
    expect(st(w).active).toBe("sessions");
    w = patch(w, [
      { path: "tab_remove", value: "processes" },
      { path: "tab_remove", value: "sessions" },
    ]);
    expect(st(w).spec.tabs.map((t) => t.id)).toEqual(["sessions"]);
    const r = kind.reduce(kind.init(tabs as never, SIZE) as never, { type: "patch", ops: [{ path: "tab_remove", value: "sessions" }] });
    expect(r.effects).toEqual([]);
  });

  test("a click on the strip still finds the right tab after an add", () => {
    let w = kind.init(tabs as never, SIZE);
    w = patch(w, [{ path: "tab_add", value: { tab: newTab, index: 1 } }]);
    const v = kind.render(w as never, SIZE, theme);
    expect(v.hit(0, 2)).toMatchObject({ type: "tab", id: "extra" });
  });
});
