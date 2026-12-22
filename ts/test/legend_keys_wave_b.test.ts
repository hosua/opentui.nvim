// Rule 07 for the wave B windows: every key that does something is in the legend, and nothing else
// does anything. Each window is sent a fixed list of keys in a handful of states; the keys that
// change the state or ask for an effect must be exactly the legend's keys (and the arrow aliases of
// j and k). Digits are counts in table and tree (a count is not an action) and tab selectors in tabs.
import { describe, expect, test } from "bun:test";
import { footerFit, legendDropOrder, type PriorityItem } from "../src/lib/legend.ts";
import type { AnyKind } from "../src/lib/ui/kind.ts";
import { windowKind } from "../src/lib/ui/kinds.ts";
import type { ListSpec } from "../src/lib/ui/section_list/model.ts";
import type { TableSpec } from "../src/lib/ui/table/model.ts";
import type { TabsSpec } from "../src/lib/ui/tabs/model.ts";
import type { TreeSpec } from "../src/lib/ui/tree/model.ts";
import { fx, press } from "./helpers/wave_b.ts";

const SENT = [
  ..."abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789[]/",
  "tab",
  "S-tab",
  "C-c",
  "C-d",
  "C-u",
  "C-f",
  "C-b",
  "home",
  "end",
  "pageup",
  "pagedown",
  "S-down",
  "S-up",
  "up",
  "down",
  "left",
  "right",
  "space",
  "return",
  "escape",
];
const DIGITS = new Set("0123456789");

const NAMES: Record<string, string[]> = {
  enter: ["return"],
  esc: ["escape"],
  Esc: ["escape"],
  tab: ["tab"],
  space: ["space"],
  gg: ["g"],
  Home: ["home"],
  End: ["end"],
  PgUp: ["pageup"],
  PgDn: ["pagedown"],
  za: ["z"],
  zR: ["z"],
  zM: ["z"],
  "[": ["["],
  "]": ["]"],
};
function legendNames(items: readonly PriorityItem[]): string[] {
  const out: string[] = [];
  for (const it of items) {
    const key = it.key;
    const range = /^1-(\d)$/.exec(key);
    if (range) {
      for (let n = 1; n <= Number(range[1]); n++) out.push(String(n));
      continue;
    }
    // "/" is the search key itself; "[/]" is the two tab keys.
    const parts = key === "/" ? ["/"] : key.split("/").filter((p, _i, all) => p !== "" || all.length === 1);
    for (const part of key === "[/]" ? ["[", "]"] : parts) {
      const ctrl = /^<(C-.)>$/.exec(part);
      out.push(...(ctrl ? [ctrl[1] as string] : (NAMES[part] ?? [part])));
    }
  }
  return out;
}
/** Arrows are aliases of j and k, shift-arrows of J and K (07). */
const ALIASES: Record<string, string[]> = { j: ["down"], k: ["up"], J: ["S-down", "C-d", "pagedown"], K: ["S-up", "C-u", "pageup"] };
const withAliases = (keys: string[]) => keys.flatMap((k) => [k, ...(ALIASES[k] ?? [])]);
const sorted = (xs: Iterable<string>) => [...new Set(xs)].sort();

/** The state as text, without the navigation bookkeeping index (it is re-synced by any nav key and means nothing). */
const stable = (s: unknown) => JSON.stringify(s, (k, v) => (k === "nav" && v && typeof v === "object" ? { ...v, cursor: 0 } : v));

function active(kind: AnyKind, state: unknown, counts: boolean): string[] {
  return SENT.filter((k) => {
    if (counts && DIGITS.has(k)) return false;
    const r = press(kind, state, [k]);
    return r.effects.length > 0 || stable(r.state) !== stable(state);
  });
}

/** `states` are the states to probe; the union of their active keys must be the union of their legends. */
function drift(name: string, kind: AnyKind, states: unknown[], opts: { counts: boolean; skipSearch?: boolean }) {
  test(name, () => {
    const got: string[] = [];
    const allowed: string[] = [];
    for (const s of states) {
      const legend = kind.legend(s as never);
      if (kind.capturing(s as never)) continue;
      const names = withAliases(legendNames(legend)).filter((k) => SENT.includes(k) && !(opts.counts && DIGITS.has(k)));
      const a = active(kind, s, opts.counts);
      for (const k of a) expect(names).toContain(k);
      got.push(...a);
      allowed.push(...names);
    }
    expect(sorted(got)).toEqual(sorted(allowed));
  });
}

const SIZE = { w: 100, h: 24 };
const table = fx<TableSpec>("table_demo.json");
const tree = fx<TreeSpec>("tree_demo.json");
const list = fx<ListSpec>("list_demo.json");
const tabs = fx<TabsSpec>("tabs_demo.json");
const content = (row: string) => ({ path: "preview", value: { row, kind: "lines", lines: Array.from({ length: 80 }, (_, i) => `l${i}`) } });

/** First row, last row, with a search active, and (for the pane) with content to scroll. */
function variants(kind: AnyKind, spec: unknown): unknown[] {
  const first = kind.init(spec as never, SIZE);
  const last = press(kind, first, ["G"]).state;
  const out = [first, last];
  const search = (spec as { search?: boolean }).search;
  if (search) out.push(press(kind, first, ["/", "e", "return"]).state);
  const withText = out.map((s) => {
    const row = kind.row(s as never);
    return row ? kind.reduce(s as never, { type: "patch", ops: [content(row)] }).state : s;
  });
  // and one with the pane already scrolled, where C-b has somewhere to go
  return [...withText, press(kind, withText[0], ["C-f"]).state];
}

describe("table: the keys that do something are the legend's", () => {
  for (const [name, spec] of [
    ["multi, search, preview", { ...table, preview: { position: "right", has_on_preview: true } }],
    ["plain", { ...table, multi: false, search: false, keys: [] }],
  ] as const) {
    const kind = windowKind(spec as never);
    drift(name, kind, variants(kind, spec), { counts: true });
  }
  test("C-c and the side arrows do nothing", () => {
    const kind = windowKind(table as never);
    for (const k of ["C-c", "left", "right", "S-tab", "C-f", "C-b"])
      expect(active(kind, kind.init(table as never, SIZE), true)).not.toContain(k);
  });
});

describe("tree: the keys that do something are the legend's", () => {
  for (const [name, spec] of [
    ["multi, search, preview", { ...tree, preview: { position: "bottom", has_on_preview: true } }],
    ["plain", { ...tree, multi: false, search: false, keys: [] }],
  ] as const) {
    const kind = windowKind(spec as never);
    const first = kind.init(spec as never, SIZE);
    // a leaf, a closed lazy branch, an open branch: l, h, tab, J behave differently on each
    const states = [first, press(kind, first, ["j"]).state, press(kind, first, ["J"]).state, ...variants(kind, spec)];
    drift(name, kind, states, { counts: true });
  }
});

describe("list with a preview pane: the pane's keys are in the legend", () => {
  const spec = { ...list, preview: { position: "right", has_on_preview: true } };
  const kind = windowKind(spec as never);
  test("p and C-f/C-b are listed, and do something, only where the pane fits", () => {
    const wide = press(kind, kind.init(spec as never, SIZE), ["j", "j"]).state;
    const withText = kind.reduce(wide as never, { type: "patch", ops: [content("wt")] }).state;
    expect(active(kind, withText, true)).toEqual(expect.arrayContaining(["p", "C-f"]));
    expect(legendNames(kind.legend(withText as never))).toEqual(expect.arrayContaining(["p", "C-f", "C-b"]));
    const small = kind.reduce(withText as never, { type: "size", size: { w: 50, h: 20 } }).state;
    expect(legendNames(kind.legend(small as never))).not.toContain("p");
  });
});

describe("tabs: the keys that do something are the active tab's legend plus the tab keys", () => {
  const kind = windowKind(tabs as never);
  const first = kind.init(tabs as never, SIZE);
  const lines = Array.from({ length: 80 }, (_, i) => `l${i}`);
  // each tab at its first row, its last row, with a search active; the tree tab with its pane scrolled
  const states: unknown[] = [];
  for (const go of [[], ["2"], ["3"]]) {
    const at = press(kind, first, go).state;
    states.push(at, press(kind, at, ["G"]).state, press(kind, at, ["/", "e", "return"]).state);
  }
  const cleanup = press(kind, first, ["3"]).state;
  const shown = kind.reduce(cleanup as never, {
    type: "patch",
    ops: [{ path: "tabs.cleanup.preview", value: { row: "src", kind: "lines", lines } }],
  }).state;
  states.push(shown, press(kind, shown, ["C-f"]).state);
  drift("every tab", kind, states, { counts: false });
  test("4 to 9 do nothing in a three-tab window", () => {
    for (const k of ["4", "5", "6", "7", "8", "9"]) expect(active(kind, first, false)).not.toContain(k);
  });
  test("while a tab reads a search, digits and brackets belong to the search", () => {
    const searching = press(kind, first, ["/"]).state;
    expect(kind.capturing(searching as never)).toBe(true);
    expect(kind.legend(searching as never).map((i) => i.key)).toEqual(["type", "enter", "esc"]);
  });
});

describe('esc = "close": a transient picker closes on Esc, and the legend says so', () => {
  const specs: [string, unknown][] = [
    ["list", { ...list, esc: "close" }],
    ["table", { ...table, esc: "close" }],
    ["tree", { ...tree, esc: "close" }],
    ["list with a pane", { ...list, esc: "close", preview: { position: "right", has_on_preview: true } }],
  ];
  for (const [name, spec] of specs) {
    const kind = windowKind(spec as never);
    const first = kind.init(spec as never, SIZE);
    test(`${name}: Esc quits, the legend has q/Esc last, and it never drops`, () => {
      const r = press(kind, first, ["escape"]);
      expect(r.effects).toEqual([{ type: "quit" }]);
      const keys = kind.legend(first as never).map((i) => i.key);
      expect(keys[keys.length - 1]).toBe("q/Esc");
      expect(legendDropOrder(kind.legend(first as never))).not.toContain("q/Esc");
      expect(
        footerFit(
          kind.legend(first as never).map((i) => [i.key, i.desc] as const),
          24,
        ).map(([k]) => k),
      ).toContain("q/Esc");
    });
    test(`${name}: with a search active Esc clears it first, and q alone is listed`, () => {
      if (!(spec as { search?: boolean }).search) return;
      const found = press(kind, first, ["/", "e", "return"]).state;
      expect(kind.legend(found as never).map((i) => i.key)).toContain("esc");
      expect(kind.legend(found as never).map((i) => i.key)).not.toContain("q/Esc");
      const cleared = press(kind, found, ["escape"]);
      expect(cleared.effects).toEqual([]);
      expect(press(kind, cleared.state, ["escape"]).effects).toEqual([{ type: "quit" }]);
    });
  }
  {
    // a list also needs a row under the cursor (space marks) and a collapsed header (l opens it)
    const spec = { ...list, esc: "close" };
    const kind = windowKind(spec as never);
    const first = kind.init(spec as never, SIZE);
    const states = [...variants(kind, spec), press(kind, first, ["j", "j"]).state, press(kind, first, ["G", "k"]).state];
    drift("list", kind, states, { counts: true });
  }
  drift(
    "table",
    windowKind({ ...table, esc: "close" } as never),
    variants(windowKind({ ...table, esc: "close" } as never), { ...table, esc: "close" }),
    { counts: true },
  );
  drift(
    "tree",
    windowKind({ ...tree, esc: "close" } as never),
    variants(windowKind({ ...tree, esc: "close" } as never), { ...tree, esc: "close" }),
    { counts: true },
  );
  test("without the option Esc does nothing in a main window", () => {
    for (const spec of [list, table, tree]) {
      const kind = windowKind(spec as never);
      expect(press(kind, kind.init(spec as never, SIZE), ["escape"]).effects).toEqual([]);
    }
  });
});
