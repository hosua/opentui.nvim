// SectionList: the reducer (cursor, folds, marks, search, patches), the key table that is both
// the binding and the legend, the legend fit, and the two-column layout math.
import { describe, expect, test } from "bun:test";
import { readFileSync } from "node:fs";
import { join } from "node:path";
import { fromNvimKey } from "../src/lib/keys.ts";
import { balance, GUTTER, MIN_DESC, ncols } from "../src/lib/layout.ts";
import { footerFit, footerKey, footerWidth, legendDropOrder } from "../src/lib/legend.ts";
import { bindings, legendOf, SEARCH_LEGEND } from "../src/lib/ui/section_list/keytable.ts";
import {
  type Action,
  type Effect,
  initState,
  type ListSpec,
  type ListState,
  matches,
  reduce,
  type Stop,
  stops,
} from "../src/lib/ui/section_list/model.ts";
import { legendMessage } from "../src/lib/ui/Window.tsx";

const spec = JSON.parse(readFileSync(join(import.meta.dir, "fixtures/list_demo.json"), "utf8")) as ListSpec;

/** Press keys one after another; returns the final state and every effect on the way. */
function press(keys: string[], from: ListState = initState(spec, 20)) {
  let state = from;
  const effects: Effect[] = [];
  for (const key of keys) {
    const r = reduce(state, { type: "key", key });
    state = r.state;
    effects.push(...r.effects);
  }
  return { state, effects };
}
const at = (s: ListState) => (s.cursor.row ? `${s.cursor.section}/${s.cursor.row}` : s.cursor.section);

describe("cursor", () => {
  test("starts on the first header; stops only on headers and rows", () => {
    const s = initState(spec, 20);
    expect(at(s)).toBe("intro");
    const list = stops(s).map((x) => (x.row ? `${x.section}/${x.row}` : x.section));
    expect(list).toEqual([
      "intro",
      "targets",
      "targets/wt",
      "targets/trunk",
      "targets/other",
      "keys",
      "keys/k1",
      "keys/k2",
      "keys/k3",
      "meaning",
      "meaning/m1",
      "meaning/m2",
      "meaning/m3",
      "meaning/m4",
      "old",
      "empty",
    ]);
  });

  test("j k move one stop, counts repeat, gg and G jump to the ends, the cursor stays inside", () => {
    expect(at(press(["j", "j"]).state)).toBe("targets/wt");
    expect(at(press(["j", "j", "k"]).state)).toBe("targets");
    expect(at(press(["3", "j"]).state)).toBe("targets/trunk");
    expect(at(press(["G"]).state)).toBe("empty");
    expect(at(press(["G", "g", "g"]).state)).toBe("intro");
    expect(at(press(["k"]).state)).toBe("intro");
    expect(at(press(["G", "j"]).state)).toBe("empty");
  });

  test("arrow keys move like j and k", () => {
    expect(at(press(["down", "down", "up"]).state)).toBe("targets");
  });

  test("J and K jump between headers (also C-d, C-u, PgDn, PgUp and shift arrows)", () => {
    expect(at(press(["J"]).state)).toBe("targets");
    expect(at(press(["J", "j", "j", "J"]).state)).toBe("keys");
    expect(at(press(["J", "j", "K"]).state)).toBe("targets");
    expect(at(press(["C-d", "C-d"]).state)).toBe("keys");
    expect(at(press(["pagedown"]).state)).toBe("targets");
    expect(at(press(["pagedown", "pagedown"]).state)).toBe("keys");
    expect(at(press(["pagedown", "pagedown", "pageup"]).state)).toBe("targets");
    expect(at(press(["C-d", "C-u"]).state)).toBe("intro");
    expect(at(press(["S-down", "S-down", "S-up"]).state)).toBe("targets");
    expect(at(press(["K"]).state)).toBe("intro");
  });
  test("Home and End go to the first and last row, counts included", () => {
    expect(at(press(["end"]).state)).toBe("empty");
    expect(at(press(["end", "home"]).state)).toBe("intro");
    expect(at(press(["2", "home"]).state)).toBe("targets");
    expect(at(press(["2", "end"]).state)).toBe("targets");
  });
});

describe("folds", () => {
  const onTargets = (extra: string[] = []) => press(["j", ...extra]);

  test("collapsed sections start closed and hide their rows from the cursor", () => {
    const s = initState(spec, 20);
    expect(s.collapsed.old).toBe(true);
    expect(stops(s).some((x) => x.section === "old" && x.row)).toBe(false);
  });

  test("enter, za and tab toggle the section; l opens, h closes", () => {
    expect(onTargets(["return"]).state.collapsed.targets).toBe(true);
    expect(onTargets(["return", "return"]).state.collapsed.targets).toBeUndefined();
    expect(onTargets(["z", "a"]).state.collapsed.targets).toBe(true);
    expect(onTargets(["tab"]).state.collapsed.targets).toBe(true);
    expect(onTargets(["h"]).state.collapsed.targets).toBe(true);
    expect(onTargets(["h", "l"]).state.collapsed.targets).toBeUndefined();
  });

  test("closing from inside a section puts the cursor on its header", () => {
    const s = press(["j", "j", "h"]).state;
    expect(at(s)).toBe("targets");
  });

  test("zM closes all, zR opens all; z with an unknown second key does nothing", () => {
    const closed = press(["z", "M"]).state;
    expect(Object.keys(closed.collapsed).sort()).toEqual(["empty", "intro", "keys", "meaning", "old", "targets"]);
    expect(Object.keys(press(["z", "M", "z", "R"]).state.collapsed)).toEqual([]);
    const s = press(["z", "x", "j"]).state;
    expect(at(s)).toBe("targets");
    expect(s.z).toBe(false);
  });
});

describe("select, actions and marks", () => {
  test("enter on a row asks for a select event with the row, section, marks and query", () => {
    const r = press(["j", "j", "return"]);
    expect(r.effects).toEqual([{ type: "event", event: { action: "select", row: "wt", section: "targets", marked: [], query: "" } }]);
  });

  test("enter on a disabled row does nothing", () => {
    const r = press(["G", "k", "k", "return"]);
    expect(at(r.state)).toBe("meaning/m4");
    expect(press(["J", "J", "j", "j", "j", "return"]).effects).toEqual([]);
  });

  test("space marks and unmarks the row under the cursor and reports the marks; headers cannot be marked", () => {
    const a = press(["j", "j", "space"]);
    expect(a.state.marked).toEqual(["wt"]);
    expect(a.effects).toEqual([{ type: "event", event: { action: "marks", row: "wt", section: "targets", marked: ["wt"], query: "" } }]);
    expect(press(["j", "j", "space", "space"]).state.marked).toEqual([]);
    expect(press(["j", "space"]).effects).toEqual([]);
  });

  test("space does nothing without `multi`", () => {
    const s = initState({ ...spec, multi: false }, 20);
    expect(press(["j", "j", "space"], s).state.marked).toEqual([]);
  });

  test("a key from the spec fires its action", () => {
    const r = press(["j", "j", "t"]);
    expect(r.effects).toEqual([{ type: "event", event: { action: "tag", row: "wt", section: "targets", marked: [], query: "" } }]);
  });

  test("q asks to quit", () => {
    expect(press(["q"]).effects).toEqual([{ type: "quit" }]);
  });

  test("rows marked in the spec start marked", () => {
    const withMark: ListSpec = {
      ...spec,
      sections: spec.sections.map((s) =>
        s.id === "targets" && Array.isArray(s.rows)
          ? { ...s, rows: s.rows.map((r) => (r.id === "trunk" ? { ...r, marked: true } : r)) }
          : s,
      ),
    };
    expect(initState(withMark, 20).marked).toEqual(["trunk"]);
  });
});

describe("search", () => {
  test("/ opens the prompt, typing builds the query, enter jumps to the first match, n and N cycle", () => {
    const open = press(["/"]).state;
    expect(open.nav.searching).toBe(true);
    const found = press(["/", "d", "i", "f", "f", "return"]).state;
    expect(found.nav.searching).toBe(false);
    expect(found.nav.query).toBe("diff");
    expect(at(found)).toBe("keys/k1");
    const next = press(["n"], found).state;
    expect(at(next)).toBe("keys/k1"); // one match: stays
    // Several matches: n goes to the next one in order, N back, both wrap.
    const two = press(["/", "a", "return"]).state;
    const hits = matches(two, "a");
    expect(hits.length).toBeGreaterThan(3);
    const list = stops(two);
    expect(list[hits[0] as number]).toEqual(two.cursor);
    expect(stops(press(["n"], two).state)[hits[1] as number]).toEqual(press(["n"], two).state.cursor);
    expect(press(["N"], two).state.cursor).toEqual(list[hits[hits.length - 1] as number] as Stop);
  });

  test("keys typed in the prompt are text, not commands (q does not quit)", () => {
    const r = press(["/", "q", "j"]);
    expect(r.effects).toEqual([]);
    expect(r.state.nav.input).toBe("qj");
  });

  test("esc cancels the prompt; esc with an active query clears it; a missed search is flagged", () => {
    expect(press(["/", "x", "escape"]).state.nav.searching).toBe(false);
    const q = press(["/", "w", "o", "r", "k", "return"]).state;
    expect(press(["escape"], q).state.nav.query).toBe("");
    const miss = press(["/", "z", "z", "z", "return"]).state;
    expect(miss.nav.notFound).toBe(true);
  });

  test("/ n N are ignored without `search`", () => {
    const s = initState({ ...spec, search: false }, 20);
    expect(press(["/"], s).state.nav.searching).toBe(false);
  });
});

describe("patches", () => {
  const patch = (st: ListState, ops: { path: string; value: unknown }[]) => reduce(st, { type: "patch", ops } as Action).state;

  test("replacing a section's rows keeps the cursor on the same id", () => {
    const st = press(["j", "j", "j"]).state; // targets/trunk
    const next = patch(st, [
      {
        path: "sections.targets.rows",
        value: [
          { id: "new", label: "new" },
          { id: "trunk", label: "origin/main" },
        ],
      },
    ]);
    expect(at(next)).toBe("targets/trunk");
  });

  test("when the row is gone the cursor takes the nearest stop by position", () => {
    const st = press(["j", "j", "j"]).state;
    const next = patch(st, [{ path: "sections.targets.rows", value: [{ id: "only", label: "only" }] }]);
    expect(at(next)).toBe("targets/only");
  });

  test("title, marks (existing ids only) and `loading` rows", () => {
    const st = initState(spec, 20);
    const next = patch(st, [
      { path: "title", value: "Renamed" },
      { path: "marks", value: ["wt", "ghost"] },
      { path: "sections.empty.rows", value: "loading" },
    ]);
    expect(next.spec.title).toBe("Renamed");
    expect(next.marked).toEqual(["wt"]);
    expect(next.spec.sections.find((s) => s.id === "empty")?.rows).toBe("loading");
  });

  test("marks of rows that disappeared are dropped; unknown paths are ignored", () => {
    const st = press(["j", "j", "space"]).state;
    const next = patch(st, [
      { path: "sections.targets.rows", value: [{ id: "x", label: "x" }] },
      { path: "nope", value: 1 },
    ]);
    expect(next.marked).toEqual([]);
  });
});

describe("clicks", () => {
  test("clicking a row moves the cursor, clicking it again selects, clicking a header folds", () => {
    const st = initState(spec, 20);
    const a = reduce(st, { type: "click", stop: { section: "targets", row: "wt" } });
    expect(at(a.state)).toBe("targets/wt");
    expect(a.effects).toEqual([]);
    const b = reduce(a.state, { type: "click", stop: { section: "targets", row: "wt" }, select: true });
    expect(b.effects[0]).toMatchObject({ type: "event", event: { action: "select" } });
    const c = reduce(st, { type: "click", stop: { section: "targets" } });
    expect(c.state.collapsed.targets).toBe(true);
  });
});

describe("the key table is the binding and the legend", () => {
  const SPECS: Record<string, ListSpec> = {
    all: spec,
    plain: { ...spec, multi: false, search: false, keys: [] },
    filter: { ...spec, search_mode: "filter" },
  };
  /** Every action name the table binds, except the ones nav.ts and the reducer handle by themselves. */
  const KEYS_PRESSED = [
    "j",
    "k",
    "down",
    "up",
    "J",
    "K",
    "C-d",
    "C-u",
    "home",
    "end",
    "pageup",
    "pagedown",
    "S-down",
    "S-up",
    "l",
    "h",
    "tab",
    "space",
    "return",
    "q",
    "G",
    "g",
    "t",
    "D",
    "/",
    "n",
    "N",
    "escape",
  ];

  /** On a row (the second one), with a search committed when the window has search. */
  const withQuery = (sp: ListSpec): ListState => {
    const s = press(["j", "j"], initState(sp, 20)).state;
    return sp.search ? { ...s, nav: { ...s.nav, query: "t" } } : s;
  };

  for (const [name, sp] of Object.entries(SPECS)) {
    test(`${name}: every legend entry names keys that do something`, () => {
      const b = bindings(sp, true);
      for (const bind of b.binds) {
        for (const key of Object.keys(bind.keys)) {
          const chord = key.length === 2 && key.startsWith("z");
          const start = withQuery(sp);
          const from = press(chord ? ["z", key[1] as string] : [key], start);
          const base = { state: start, effects: [] as Effect[] };
          const moved = JSON.stringify(from.state) !== JSON.stringify(base.state) || from.effects.length > 0;
          // `l` on a row and `g` alone only arm something; both still count as bound keys.
          if (!moved && !["l", "g"].includes(key))
            throw new Error(`${name}: legend entry "${bind.label}" binds "${key}" but it does nothing`);
        }
      }
    });

    test(`${name}: no key does something that the legend does not list`, () => {
      const listed = new Set(Object.keys(bindings(sp, true).keys));
      for (const key of KEYS_PRESSED) {
        const base = { state: withQuery(sp), effects: [] as Effect[] };
        const r = press([key], base.state);
        const did = JSON.stringify(r.state) !== JSON.stringify(base.state) || r.effects.length > 0;
        if (did && !listed.has(key)) throw new Error(`${name}: "${key}" does something but no legend entry lists it`);
      }
    });
  }

  test("the legend follows the spec: space only with multi, / only with search, n/N and esc only with a query", () => {
    const labels = (s: ListSpec, q = false) => legendOf(bindings(s, q)).map((i) => i.key);
    expect(labels(spec)).toContain("space");
    expect(labels({ ...spec, multi: false })).not.toContain("space");
    expect(labels({ ...spec, search: false })).not.toContain("/");
    expect(labels(spec)).not.toContain("n/N");
    expect(labels(spec, true)).toContain("n/N");
    expect(labels(spec, true)).toContain("esc");
  });

  test("⏎ says what it does: a custom word, and nothing at all where it does nothing", () => {
    const enter = (s: ListSpec) => legendOf(bindings(s, false)).find((i) => i.key === "enter");
    expect(enter(spec)?.desc).toBe("select");
    expect(enter({ ...spec, select_desc: "load" })?.desc).toBe("load");
    // a multi list with no on_select: ⏎ on a row does nothing, so it is not in the legend (rule 07)
    expect(enter({ ...spec, multi: true, has_on_select: false })).toBeUndefined();
    expect(enter({ ...spec, has_on_select: true })?.desc).toBe("select");
    // a description of its own keeps it listed, even without on_select (it still selects: the plugin said so)
    expect(enter({ ...spec, has_on_select: false, select_desc: "mark" })?.desc).toBe("mark");
  });

  test("with ⏎ unlisted it still folds a header, and the key table stays in step", () => {
    const sp: ListSpec = { ...spec, multi: true, has_on_select: false };
    const b = bindings(sp, false);
    expect(b.keys.return).toBe("nav");
    expect(b.binds.some((x) => x.hidden)).toBe(true);
    const onHeader = press(["j", "return"], initState(sp, 20)); // intro header folds
    expect(onHeader.state.collapsed.targets === true || onHeader.state.collapsed.intro === true).toBe(true);
  });

  test("the plugin's own keys are listed after the standard ones, q close is last with priority 0", () => {
    const items = legendOf(bindings(spec, false));
    expect(items.slice(-3)).toEqual([
      { key: "t", desc: "tag", priority: 2 },
      { key: "D", desc: "discard", priority: 3 },
      { key: "q", desc: "close", priority: 0 },
    ]);
  });

  test("search mode lists its own keys", () => {
    expect(SEARCH_LEGEND.map((i) => i.key)).toEqual(["type", "enter", "esc"]);
  });

  test("Neovim key notation maps to key names", () => {
    expect(fromNvimKey("<Space>")).toBe("space");
    expect(fromNvimKey("<CR>")).toBe("return");
    expect(fromNvimKey("<C-X>")).toBe("C-x");
    expect(fromNvimKey("<Tab>")).toBe("tab");
    expect(fromNvimKey("x")).toBe("x");
    expect(fromNvimKey("<Bogus>")).toBeNull();
    expect(fromNvimKey("ab")).toBeNull();
  });
});

describe("legend fit", () => {
  const items = legendOf(bindings(spec, false));
  const raw = items.map((i) => [i.key, i.desc] as const);

  test("legendDropOrder: q and priority 0 are never in it", () => {
    const order = legendDropOrder(items);
    expect(order).not.toContain("q");
    expect(order.length).toBe(items.length - 1);
    expect(
      legendDropOrder([
        { key: "x", desc: "x", priority: 0 },
        { key: "q", desc: "close" },
      ]),
    ).toEqual([]);
  });

  test("at every width q close stays, the order is kept, and what is left fits when it can", () => {
    for (let cols = 12; cols <= 160; cols += 4) {
      const fit = footerFit(raw, cols, legendDropOrder(items));
      expect(fit.at(-1)).toEqual(["q", "close"]);
      const keys = fit.map(([k]) => k);
      const original = raw.map(([k]) => footerKey(k)).filter((k) => keys.includes(k));
      expect(keys).toEqual(original);
      if (fit.length > 1) expect(footerWidth(fit)).toBeLessThanOrEqual(cols - 4);
    }
  });

  test("the legend message carries icons and the drop order in icon keys", () => {
    const m = legendMessage(items);
    expect(m.items.find((i) => i.desc === "select")?.key).toBe("⏎");
    expect(m.items.find((i) => i.desc === "mark")?.key).toBe("␣");
    expect(m.items.find((i) => i.desc === "fold")?.key).toBe("⇥/za");
    expect(m.items.at(-1)).toEqual({ key: "q", desc: "close", priority: 0 });
    expect(m.drop?.[0]).toBe("V");
    expect(new Set(m.drop)).toEqual(new Set(m.items.slice(0, -1).map((i) => i.key)));
  });
});

describe("two-column layout math", () => {
  test("balance minimises the taller column; the left wins a tie; blocks never split", () => {
    expect(balance([{ h: 5 }, { h: 5 }])).toBe(1);
    expect(balance([{ h: 3 }, { h: 3 }, { h: 3 }])).toBe(1); // 6 vs 3 and 3 vs 6 tie: the first cut wins, as in the Lua original
    expect(balance([{ h: 8 }, { h: 2 }, { h: 2 }, { h: 2 }, { h: 2 }])).toBe(1);
    expect(balance([{ h: 4 }])).toBe(1);
  });

  test("ncols: one column when narrow or with a single block, two when both columns keep their description", () => {
    const o = { avail: 120, content: 50, nblocks: 3, minCol: 30 };
    expect(ncols("auto", o)).toBe(2);
    expect(ncols("auto", { ...o, avail: 60 })).toBe(1);
    expect(ncols("auto", { ...o, nblocks: 1 })).toBe(1);
    expect(ncols(1, o)).toBe(1);
    expect(ncols(2, { ...o, avail: 40 })).toBe(2);
    expect(GUTTER).toBe(2);
    expect(MIN_DESC).toBe(24);
  });
});
