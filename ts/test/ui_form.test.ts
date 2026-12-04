// Form: toggles and choices cycle, text and number fields edit in place, numbers are validated,
// ^S submits the values, Esc leaves.
import { describe, expect, test } from "bun:test";
import { readFileSync } from "node:fs";
import { join } from "node:path";
import { type FormSpec, type FormState, initState, legendOf, parseNumber, reduce } from "../src/lib/ui/form/model.ts";

const spec = JSON.parse(readFileSync(join(import.meta.dir, "fixtures/form_demo.json"), "utf8")) as FormSpec;
const run = (keys: string[], from: FormState = initState(spec)) => {
  let state = from;
  const effects: unknown[] = [];
  for (const key of keys) {
    const r = reduce(state, { type: "key", key });
    state = r.state;
    effects.push(...r.effects);
  }
  return { state, effects };
};
const changed = (row: string, value: unknown) => ({ type: "event", event: { action: "change", row, value } });

describe("form reducer", () => {
  test("initial values come from the spec, with defaults per type", () => {
    expect(initState(spec).values).toEqual({ name: "opentui", auto: true, mode: "safe", retries: 3 });
    const bare: FormSpec = {
      ...spec,
      fields: [
        { id: "t", label: "T", type: "text" },
        { id: "b", label: "B", type: "toggle" },
        { id: "c", label: "C", type: "choice", choices: ["x", "y"] },
        { id: "n", label: "N", type: "number" },
      ],
    };
    expect(initState(bare).values).toEqual({ t: "", b: false, c: "x", n: 0 });
  });

  test("j/k move between fields and clamp", () => {
    expect(run(["j", "j"]).state.cursor).toBe(2);
    expect(run(["k"]).state.cursor).toBe(0);
    // the arrows are aliases; Tab, G and the rest are not bound (the legend lists j/k only)
    expect(run(["down", "down", "up"]).state.cursor).toBe(1);
    expect(run(["tab", "G"]).state.cursor).toBe(0);
    expect(run(["j", "j", "j", "j", "j"]).state.cursor).toBe(3);
  });

  test("a toggle flips on ⏎ and on ␣, and reports the change", () => {
    const a = run(["j", "return"]);
    expect(a.state.values.auto).toBe(false);
    expect(a.effects).toEqual([changed("auto", false)]);
    const b = run(["j", "space", "space"]);
    expect(b.state.values.auto).toBe(true);
    expect(b.effects).toEqual([changed("auto", false), changed("auto", true)]);
  });

  test("a choice cycles with ⏎, ␣, l and back with h", () => {
    const c = run(["j", "j", "return"]);
    expect(c.state.values.mode).toBe("paranoid");
    expect(c.effects).toEqual([changed("mode", "paranoid")]);
    expect(run(["j", "j", "return", "return"]).state.values.mode).toBe("fast");
    expect(run(["j", "j", "h"]).state.values.mode).toBe("fast");
    expect(run(["j", "j", "l", "l"]).state.values.mode).toBe("fast");
    // h and l do nothing on other types
    expect(run(["j", "l"]).state.values.auto).toBe(true);
  });

  test("a text field edits in place: ⏎ starts, typing changes, ⏎ keeps and reports", () => {
    const a = run(["return", "x", "y"]);
    expect(a.state.edit?.text).toBe("opentuixy");
    expect(a.effects).toEqual([]);
    const b = run(["return"], a.state);
    expect(b.state.values.name).toBe("opentuixy");
    expect(b.state.edit).toBeNull();
    expect(b.effects).toEqual([changed("name", "opentuixy")]);
  });

  test("Esc while editing drops the edit and keeps the form open; Esc after that cancels", () => {
    const a = run(["return", "x", "escape"]);
    expect(a.state.values.name).toBe("opentui");
    expect(a.state.edit).toBeNull();
    expect(a.effects).toEqual([]);
    expect(run(["escape"], a.state).effects).toEqual([{ type: "quit" }]);
    expect(run(["q"]).effects).toEqual([{ type: "quit" }]);
  });

  test("typing j, k and q into a text field is typing, not moving or quitting", () => {
    const a = run(["return", "j", "k", "q"]);
    expect(a.state.edit?.text).toBe("opentuijkq");
    expect(a.state.cursor).toBe(0);
    expect(a.effects).toEqual([]);
  });

  test("^S submits all values", () => {
    const r = run(["j", "return", "C-s"]);
    expect(r.effects.at(-1)).toEqual({
      type: "event",
      event: { action: "submit", value: { name: "opentui", auto: false, mode: "safe", retries: 3 } },
    });
  });

  test("^S while typing keeps the text first, then submits", () => {
    const r = run(["return", "!", "C-s"]);
    expect(r.effects).toEqual([
      changed("name", "opentui!"),
      { type: "event", event: { action: "submit", value: { name: "opentui!", auto: true, mode: "safe", retries: 3 } } },
    ]);
  });
});

describe("form numbers", () => {
  const toRetries = ["j", "j", "j", "return"];

  test("parseNumber accepts numbers and says why not", () => {
    const f = { min: 0, max: 10 };
    expect(parseNumber("7", f)).toEqual({ ok: true, value: 7 });
    expect(parseNumber(" -0.5e1 ", {})).toEqual({ ok: true, value: -5 });
    expect(parseNumber("", f)).toEqual({ ok: false, error: "not a number" });
    expect(parseNumber("12x", f)).toEqual({ ok: false, error: "not a number" });
    expect(parseNumber("11", f)).toEqual({ ok: false, error: "at most 10" });
    expect(parseNumber("-1", f)).toEqual({ ok: false, error: "at least 0" });
  });

  test("a valid number is kept as a number", () => {
    const r = run([...toRetries, "backspace", "7", "return"]);
    expect(r.state.values.retries).toBe(7);
    expect(r.effects).toEqual([changed("retries", 7)]);
  });

  test("an invalid number stays in edit mode with the reason, and blocks ^S", () => {
    const r = run([...toRetries, "backspace", "9", "9", "return"]);
    expect(r.state.edit).not.toBeNull();
    expect(r.state.errors).toEqual({ retries: "at most 10" });
    expect(r.state.values.retries).toBe(3);
    expect(r.effects).toEqual([]);
    const s = run(["C-s"], r.state);
    expect(s.effects).toEqual([]);
    // typing again clears the message; Esc restores the old value
    expect(run(["backspace"], r.state).state.errors).toEqual({});
    expect(run(["escape"], r.state).state.values.retries).toBe(3);
  });
});

describe("form legend and patches", () => {
  test("the legend follows the field under the cursor and ends with cancel", () => {
    const at = (n: number) => legendOf(run(Array(n).fill("j")).state);
    expect(at(0).map((i) => i.desc)).toEqual(["move", "edit", "submit", "cancel"]);
    expect(at(1).map((i) => i.desc)).toEqual(["move", "toggle", "submit", "cancel"]);
    expect(at(2).map((i) => i.desc)).toEqual(["move", "next", "cycle", "submit", "cancel"]);
    expect(legendOf(run(["return"]).state).map((i) => i.desc)).toEqual(["keep", "submit", "undo"]);
    for (const n of [0, 1, 2, 3]) expect(at(n).at(-1)?.priority).toBe(0);
  });

  test("a values patch from Lua sets fields; unknown ids are ignored", () => {
    const r = reduce(initState(spec), { type: "patch", ops: [{ path: "values", value: { auto: false, nope: 1, mode: "fast" } }] });
    expect(r.state.values).toEqual({ name: "opentui", auto: false, mode: "fast", retries: 3 });
  });
});

describe("form view", () => {
  test("fewer rows than fields: the cursor row scrolls into view", async () => {
    const { render } = await import("../src/lib/ui/form/view.ts");
    const { DEFAULT_THEME } = await import("../src/lib/theme.ts");
    const text = (st: FormState) =>
      render(st, { w: 40, h: 2 }, DEFAULT_THEME)
        .rows.map((r) => r.map((s) => s.t).join(""))
        .join("\n");
    expect(text(run(["j", "j", "j"]).state)).toContain("Retries");
    expect(text(run(["j", "j", "j"]).state)).not.toContain("Name");
    expect(text(initState(spec))).toContain("Name");
  });
});
