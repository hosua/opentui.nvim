// Wave D: a form as the body of a tab (session-mgr's Settings tab).
import { describe, expect, test } from "bun:test";
import { windowKind } from "../src/lib/ui/kinds.ts";
import type { Effect } from "../src/lib/ui/section_list/model.ts";
import type { TabsSpec } from "../src/lib/ui/tabs/model.ts";
import { events, frame, press, theme } from "./helpers/wave_b.ts";

const spec = {
  kind: "tabs",
  id: "mgr",
  title: "Sessions",
  has_on_tab: true,
  tabs: [
    {
      id: "list",
      title: "Sessions",
      spec: { kind: "list", id: "l", search: true, sections: [{ id: "s", title: "S", rows: [{ id: "a", label: "alpha" }] }] },
    },
    {
      id: "settings",
      title: "Settings",
      spec: {
        kind: "form",
        id: "f",
        fields: [
          { id: "auto", label: "Autoload", type: "toggle", value: false },
          { id: "mode", label: "Mode", type: "choice", choices: ["ask", "last", "never"], value: "ask" },
          { id: "every", label: "Every (min)", type: "number", value: 5, min: 1, max: 60 },
          { id: "name", label: "Name", type: "text", value: "work" },
        ],
      },
    },
  ],
} as unknown as TabsSpec;
const kind = windowKind(spec as never);
const SIZE = { w: 70, h: 14 };
const init = () => kind.init(spec as never, SIZE);
const text = (w: unknown) => frame(kind, w, SIZE).join("\n");

describe("a form tab", () => {
  test("draws the fields under the tab strip, the active tab's legend lists the form's keys and `q close`", () => {
    const w = press(kind, init(), ["2"]).state;
    const t = text(w);
    expect(t).toContain("Autoload");
    expect(t).toContain("[ ] off");
    expect(t).toContain("‹ ask ›");
    const legend = kind.legend(w as never).map((i) => `${i.key} ${i.desc}`);
    expect(legend).toContain("enter/space toggle");
    expect(legend).toContain("C-s submit");
    expect(legend.at(-1)).toBe("q/Esc close");
  });

  test("a toggle and a choice report `change` with the tab id; the value is the new one", () => {
    let w = press(kind, init(), ["2"]).state;
    const a = press(kind, w, ["return", "j", "l"]);
    expect(events(a.effects)).toEqual([
      { action: "change", row: "auto", value: true, marked: [], query: "", tab: "settings" },
      { action: "change", row: "mode", value: "last", marked: [], query: "", tab: "settings" },
    ]);
    w = a.state;
    expect(text(w)).toContain("[x] on");
    expect(text(w)).toContain("‹ last ›");
  });

  test("typing into a number field keeps the digit keys out of the tab strip; a bad value stays and says why", () => {
    let w = press(kind, init(), ["2", "j", "j", "return"]).state; // editing `every`
    w = press(kind, w, ["backspace", "9", "9", "return"]).state;
    expect(text(w)).toContain("at most 60");
    expect(text(w)).toContain("Settings"); // still on the form tab: 9 was typed, not a tab switch
    w = press(kind, w, ["return", "backspace", "backspace", "7", "return"]).state;
    expect(text(w)).not.toContain("at most 60");
    expect(text(w)).toContain("7");
  });

  test("C-s submits every value, with the tab id", () => {
    const w = press(kind, init(), ["2"]).state;
    const r = press(kind, w, ["C-s"]);
    expect(events(r.effects)).toEqual([
      {
        action: "submit",
        row: undefined,
        value: { auto: false, mode: "ask", every: 5, name: "work" },
        marked: [],
        query: "",
        tab: "settings",
      },
    ]);
  });

  test("a values patch from Lua sets fields on that tab", () => {
    const w = press(kind, init(), ["2"]).state;
    const r = kind.reduce(w as never, { type: "patch", ops: [{ path: "tabs.settings.values", value: { auto: true, mode: "never" } }] });
    expect(text(r.state)).toContain("[x] on");
    expect(text(r.state)).toContain("‹ never ›");
  });

  test("q closes the window from the form, as in every tab", () => {
    const w = press(kind, init(), ["2"]).state;
    expect(press(kind, w, ["q"]).effects).toEqual([{ type: "quit" }]);
  });

  test("a click on a field selects it, a second click flips it", () => {
    let w = press(kind, init(), ["2"]).state;
    const line = () => frame(kind, w, SIZE).findIndex((l) => l.includes("Autoload"));
    const click = (x = 4) => {
      const hit = kind.render(w as never, SIZE, theme).hit(line() + 1, x); // the Mode row
      return hit ? kind.reduce(w as never, hit) : null;
    };
    const first = click();
    expect(first).not.toBeNull();
    w = (first as { state: unknown }).state;
    expect(events((first as unknown as { effects: Effect[] }).effects)).toEqual([]);
    const second = click();
    expect(events((second as unknown as { effects: Effect[] }).effects).map((e) => e.row)).toEqual(["mode"]);
  });
});
