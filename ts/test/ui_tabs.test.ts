import { describe, expect, test } from "bun:test";
import { footerFit, legendDropOrder } from "../src/lib/legend.ts";
import { windowKind } from "../src/lib/ui/kinds.ts";
import type { TabsSpec } from "../src/lib/ui/tabs/model.ts";
import { events, frame, fx, press, theme } from "./helpers/wave_b.ts";

const spec = fx<TabsSpec>("tabs_demo.json");
const kind = windowKind(spec as never);
const SIZE = { w: 80, h: 20 };
const init = (s: TabsSpec = spec) => kind.init(s as never, SIZE);
// the window state is { s: { s: tabs state } } (busy wrapper around tabs)
type W = { s: { active: string; kids: Record<string, unknown> } };
const active = (w: unknown) => (w as W).s.active;
const text = (w: unknown, size = SIZE) => frame(kind, w, size).join("\n");

describe("tabs reducer", () => {
  test("starts on the first tab, or on `active`", () => {
    expect(active(init())).toBe("sessions");
    expect(active(init({ ...spec, active: "cleanup" }))).toBe("cleanup");
  });

  test("1-3, ] and [ switch; ] and [ wrap; a number past the last tab does nothing", () => {
    let w = init();
    w = press(kind, w, ["2"]).state;
    expect(active(w)).toBe("processes");
    w = press(kind, w, ["]", "]"]).state;
    expect(active(w)).toBe("sessions");
    w = press(kind, w, ["["]).state;
    expect(active(w)).toBe("cleanup");
    expect(active(press(kind, w, ["9"]).state)).toBe("cleanup");
  });

  test("a switch is reported when the spec listens, with the tab id", () => {
    const r = press(kind, init(), ["2"]);
    expect(events(r.effects)).toEqual([{ action: "tab", tab: "processes", marked: [], query: "" }]);
    // the event is always sent: Lua keeps its own idea of the active tab (h:marks() reads it) and only
    // calls on_tab when the plugin gave one
    expect(events(press(kind, init({ ...spec, has_on_tab: false }), ["2"]).effects)).toEqual([
      { action: "tab", tab: "processes", marked: [], query: "" },
    ]);
  });

  test("each tab keeps its cursor and folds while another is shown", () => {
    let w = press(kind, init(), ["j", "j"]).state; // sessions: cursor moved
    const before = text(w);
    w = press(kind, w, ["2", "j", "j", "3", "1"]).state;
    expect(text(w)).toBe(before);
    // the processes tab kept its cursor too
    expect(((w as W).s.kids.processes as { cursor: string }).cursor).toBe("p51877");
  });

  test("events from a tab carry its id", () => {
    const r = press(kind, init(), ["2", "return"]);
    const e = events(r.effects).find((x) => x.action === "select");
    expect(e).toMatchObject({ tab: "processes", row: "p70001" });
  });

  test("keys go to the tab, digits and brackets are the tab strip's unless the tab is reading a search", () => {
    const w = press(kind, init(), ["/"]).state;
    const typed = press(kind, w, ["2", "]"]).state;
    expect(active(typed)).toBe("sessions");
    const after = press(kind, typed, ["return"]).state;
    expect(active(press(kind, after, ["2"]).state)).toBe("processes");
  });

  test("a patch addressed to a tab changes that tab, shown or not", () => {
    const w = kind.reduce(init() as never, {
      type: "patch",
      ops: [{ path: "tabs.processes.rows", value: [{ id: "z1", cells: { pid: "1", session: "zed", mem: "1 MB", up: "1s", state: "" } }] }],
    }).state;
    expect(text(press(kind, w, ["2"]).state)).toContain("zed");
  });

  test("the legend is the active tab's, plus the tab keys before `q close`", () => {
    const keys = (w: unknown) => kind.legend(w as never).map((i) => i.key);
    expect(keys(init())).toContain("n");
    expect(keys(init()).slice(-3)).toEqual(["1-3", "[/]", "q"]);
    const procs = press(kind, init(), ["2"]).state;
    expect(keys(procs)).toContain("s");
    expect(keys(procs)).not.toContain("n");
    // while searching only the search legend shows
    expect(keys(press(kind, init(), ["/"]).state)).toEqual(["type", "enter", "esc"]);
  });

  test("clicking a tab on the strip switches to it", () => {
    const view = kind.render(init() as never, SIZE, theme);
    expect(view.hit(0, 1)).toEqual({ type: "tab", id: "sessions" });
    expect(view.hit(0, 14)).toEqual({ type: "tab", id: "processes" });
  });
});

describe("tabs view", () => {
  test("the strip names every tab with its number, the rule follows, the body is the tab's", () => {
    const f = frame(kind, init(), SIZE);
    expect(f[0]).toContain("1 Sessions  2 Processes  3 Cleanup");
    expect(f[1]).toBe("─".repeat(SIZE.w));
    expect(f.join("\n")).toContain("This project");
    expect(f.length).toBe(SIZE.h);
    for (const l of f) expect(Bun.stringWidth(l)).toBe(SIZE.w);
  });
});

describe("tabs legend follows the single-window rules (multi, range marks)", () => {
  const tabbed = {
    kind: "tabs",
    id: "t",
    tabs: [
      {
        id: "a",
        title: "Status",
        spec: {
          kind: "list",
          multi: true,
          search: true,
          sections: [{ id: "s", title: "Changes", rows: ["r1", "r2", "r3"].map((id) => ({ id, label: id })) }],
          keys: [
            { key: "D", desc: "discard", action: "d", danger: true, priority: 3 },
            { key: "e", desc: "edit", action: "e", priority: 3 },
          ],
        },
      },
      { id: "b", title: "Log", spec: { kind: "list", sections: [{ id: "s", title: "L", rows: [{ id: "x", label: "x" }] }] } },
    ],
  } as unknown as TabsSpec;
  const k = windowKind(tabbed as never);
  const start = () => k.init(tabbed as never, { w: 80, h: 20 });
  const shown = (w: unknown, cols: number) => {
    const items = k.legend(w as never);
    return footerFit(
      items.map((i) => [i.key, i.desc] as const),
      cols,
      legendDropOrder(items),
    ).map(([key]) => key);
  };

  test("idle on a row: V range is listed, and it outlives `[/]` when the legend is squeezed", () => {
    const row = press(k, start(), ["j"]).state;
    expect(k.legend(row as never).map((i) => `${i.key} ${i.desc}`)).toContain("V range");
    for (let cols = 40; cols <= 200; cols++) {
      const s = shown(row, cols);
      if (s.includes("[/]")) expect(s).toContain("V");
    }
    // wide enough for everything but `[/]`: the plain list's legend is whole
    const widths = [...Array(161).keys()].map((n) => n + 40);
    const both = widths.find((c) => shown(row, c).includes("V") && !shown(row, c).includes("[/]"));
    expect(both).toBeDefined();
  });

  test("idle on a section header: no V range", () => {
    expect(k.legend(start() as never).map((i) => i.key)).not.toContain("V");
  });

  test("ranging: the tab's own keys stay listed, as long as the legend can show anything but navigation", () => {
    const ranging = press(k, start(), ["j", "V"]).state;
    const keys = k.legend(ranging as never).map((i) => i.key);
    expect(keys).toEqual(expect.arrayContaining(["space/V", "esc", "D", "e"]));
    const s = shown(ranging, 80);
    expect(s).toEqual(expect.arrayContaining(["␣/V", "esc", "D", "e"]));
    const pri = (key: string) => k.legend(ranging as never).find((i) => i.key === key)?.priority;
    // a range does not make the tab's actions less important than moving around
    expect(pri("D")).toBeLessThanOrEqual(pri("j/k") ?? 99);
    expect(pri("e")).toBeLessThanOrEqual(pri("j/k") ?? 99);
  });
});
