// Rule 07: every key that does something is in the legend, and nothing else does anything. Each
// widget is sent a fixed list of keys in every state it has; the keys that change the state or ask
// for an effect must be exactly the legend's keys, their arrow aliases, and (for a text field) the
// editing keys. A new binding without a legend entry, or a legend entry that binds nothing, fails.
import { describe, expect, test } from "bun:test";
import { readFileSync } from "node:fs";
import { join } from "node:path";
import type { PriorityItem } from "../src/lib/legend.ts";
import {
  type ConfirmSpec,
  initState as confirmInit,
  legendOf as confirmLegend,
  reduce as confirmReduce,
} from "../src/lib/ui/confirm/model.ts";
import { type FormSpec, initState as formInit, legendOf as formLegend, reduce as formReduce } from "../src/lib/ui/form/model.ts";
import { type InputSpec, initState as inputInit, legendOf as inputLegend, reduce as inputReduce } from "../src/lib/ui/input/model.ts";

const fx = (name: string) => JSON.parse(readFileSync(join(import.meta.dir, "fixtures", name), "utf8"));
const confirm = fx("confirm_danger.json") as ConfirmSpec;
const input = fx("input_demo.json") as InputSpec;
const form = fx("form_demo.json") as FormSpec;

/** The keys sent: letters, digits, Tab, Shift-Tab, C-c, arrows, Space, and the two that act. */
const SENT = [
  ..."abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789",
  "tab",
  "S-tab",
  "C-c",
  "up",
  "down",
  "left",
  "right",
  "space",
  "return",
  "escape",
];

/** Key names a legend entry stands for: `j/k` is j and k, `enter/space` is return and space. */
const NAMES: Record<string, string> = { enter: "return", esc: "escape", tab: "tab", "S-tab": "S-tab", space: "space" };
const legendKeys = (items: readonly PriorityItem[]): string[] => items.flatMap((i) => i.key.split("/").map((k) => NAMES[k] ?? k));
/** Arrows are accepted aliases of the vim keys the legend shows (07). */
const ALIASES: Record<string, string[]> = { j: ["down"], k: ["up"], h: ["left"], l: ["right"] };
const withAliases = (keys: string[]): string[] => keys.flatMap((k) => [k, ...(ALIASES[k] ?? [])]);
/** Editing a line of text (Input, and a field being typed into): characters and the caret and delete keys. */
const TEXT = new Set([..."abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789", "space", "left", "right"]);

type Step<S> = (s: S, key: string) => { state: S; effects: unknown[] };
/** The keys of SENT that do something in state `s`: a different state, or an effect. */
function active<S>(s: S, step: Step<S>): string[] {
  return SENT.filter((k) => {
    const r = step(s, k);
    return r.effects.length > 0 || JSON.stringify(r.state) !== JSON.stringify(s);
  });
}
const sorted = (xs: Iterable<string>) => [...new Set(xs)].sort();

describe("confirm: the keys that do something are the legend's", () => {
  const step: Step<ReturnType<typeof confirmInit>> = (s, key) => confirmReduce(s, { type: "key", key });
  // Both ends of the selection, since j and k clamp.
  const states = [0, 1].map((cursor) => ({ ...confirmInit(confirm), cursor }));

  test("exactly the legend keys, the choice letters, and the arrow aliases", () => {
    const allowed = sorted(withAliases(legendKeys(confirmLegend(confirm))).filter((k) => SENT.includes(k)));
    expect(sorted(states.flatMap((s) => active(s, step)))).toEqual(allowed);
  });

  test("Tab, Shift-Tab, C-c, h, l and Space do nothing", () => {
    for (const k of ["tab", "S-tab", "C-c", "h", "l", "left", "right", "space"])
      for (const s of states) expect(active(s, step)).not.toContain(k);
  });

  test("the legend names every key it binds", () => {
    expect(legendKeys(confirmLegend(confirm))).toEqual(["y", "n", "j", "k", "return", "escape", "q"]);
  });
});

describe("input: the keys that do something are the legend's plus text editing", () => {
  const step: Step<ReturnType<typeof inputInit>> = (s, key) => inputReduce(s, { type: "key", key });
  const at = (spec: InputSpec, pos: number) => {
    const s = inputInit(spec);
    return { ...s, buf: { ...s.buf, pos } };
  };

  for (const [name, spec] of [
    ["with completion", input],
    ["without completion", { ...input, has_complete: false }],
    ["secret", { ...input, secret: true, has_complete: false }],
  ] as const) {
    test(name, () => {
      const states = [at(spec, 0), at(spec, 3), at(spec, 8)];
      const allowed = sorted([...legendKeys(inputLegend(spec)), ...TEXT].filter((k) => SENT.includes(k)));
      expect(sorted(states.flatMap((s) => active(s, step)))).toEqual(allowed);
    });
  }

  test("the legend shows Tab and Shift-Tab together exactly when the spec completes", () => {
    expect(inputLegend(input).map((i) => i.key)).toContain("tab/S-tab");
    expect(inputLegend({ ...input, has_complete: false }).map((i) => i.key)).not.toContain("tab/S-tab");
  });

  test("C-c and the up and down arrows do nothing", () => {
    for (const k of ["C-c", "up", "down"]) expect(active(at(input, 3), step)).not.toContain(k);
  });
});

describe("form: the keys that do something are the legend's plus text editing", () => {
  const step: Step<ReturnType<typeof formInit>> = (s, key) => formReduce(s, { type: "key", key });
  // One state per field (the legend differs per type), and one while typing.
  const browsing = form.fields.map((_, cursor) => ({ ...formInit(form), cursor }));
  const typing = { ...browsing[0], edit: { text: "ab", pos: 1 } } as ReturnType<typeof formInit>;

  test("browsing: every state's active keys are inside its legend, and together they are all of it", () => {
    const union: string[] = [];
    const allowedUnion: string[] = [];
    for (const s of browsing) {
      const allowed = withAliases(legendKeys(formLegend(s))).filter((k) => SENT.includes(k));
      const got = active(s, step);
      for (const k of got) expect(allowed).toContain(k);
      union.push(...got);
      allowedUnion.push(...allowed);
    }
    expect(sorted(union)).toEqual(sorted(allowedUnion));
  });

  test("h, l and the side arrows cycle a choice only; the legend lists h/l only there", () => {
    const legends = browsing.map((s) => legendKeys(formLegend(s)));
    expect(legends.map((l) => l.includes("h"))).toEqual(form.fields.map((f) => f.type === "choice"));
    browsing.forEach((s, i) => {
      const got = active(s, step);
      for (const k of ["h", "l", "left", "right"]) expect(got.includes(k)).toBe(form.fields[i]?.type === "choice");
    });
  });

  test("Tab, Shift-Tab, C-c and G do nothing", () => {
    for (const s of browsing) for (const k of ["tab", "S-tab", "C-c", "G"]) expect(active(s, step)).not.toContain(k);
  });

  test("typing: the legend's keys plus text editing", () => {
    const allowed = sorted([...legendKeys(formLegend(typing)), ...TEXT].filter((k) => SENT.includes(k)));
    expect(sorted(active(typing, step))).toEqual(allowed);
    expect(active(typing, step)).not.toContain("C-c");
  });
});
