// Confirm: the reducer (choice keys, ⏎ on the selection, moves, cancel) and its legend.
import { describe, expect, test } from "bun:test";
import { readFileSync } from "node:fs";
import { join } from "node:path";
import type { Row } from "../src/lib/rows.ts";
import { contrast, loadThemeFile } from "../src/lib/theme.ts";
import { type ConfirmSpec, initState, isDanger, legendOf, reduce } from "../src/lib/ui/confirm/model.ts";
import { render } from "../src/lib/ui/confirm/view.ts";
import { chrome } from "../src/lib/ui/window_view.ts";

const spec = JSON.parse(readFileSync(join(import.meta.dir, "fixtures/confirm_danger.json"), "utf8")) as ConfirmSpec;
const press = (keys: string[], from = initState(spec)) => {
  let state = from;
  const effects: unknown[] = [];
  for (const key of keys) {
    const r = reduce(state, { type: "key", key });
    state = r.state;
    effects.push(...r.effects);
  }
  return { state, effects };
};
const choice = (value: string) => ({ type: "event" as const, event: { action: "choice", value } });

describe("confirm reducer", () => {
  test("starts on the default choice", () => {
    expect(initState(spec).cursor).toBe(1);
    expect(
      initState({
        ...spec,
        choices: [
          { key: "a", label: "a" },
          { key: "b", label: "b" },
        ],
      }).cursor,
    ).toBe(0);
  });

  test("a choice's own key answers at once, whatever is selected", () => {
    expect(press(["y"]).effects).toEqual([choice("y")]);
    expect(press(["n"]).effects).toEqual([choice("n")]);
  });

  test("⏎ answers with the selected choice; j/k move and clamp", () => {
    expect(press(["return"]).effects).toEqual([choice("n")]);
    const up = press(["k", "k"]);
    expect(up.state.cursor).toBe(0);
    expect(up.effects).toEqual([]);
    expect(press(["k", "return"]).effects).toEqual([choice("y")]);
    expect(press(["j", "j", "j"]).state.cursor).toBe(1);
  });

  test("Esc and q cancel; a choice bound to q wins over cancel", () => {
    expect(press(["escape"]).effects).toEqual([{ type: "quit" }]);
    expect(press(["q"]).effects).toEqual([{ type: "quit" }]);
    const withQ: ConfirmSpec = {
      ...spec,
      choices: [
        { key: "q", label: "quit now" },
        { key: "n", label: "stay", default: true },
      ],
    };
    expect(press(["q"], initState(withQ)).effects).toEqual([choice("q")]);
    expect(legendOf(withQ).at(-1)).toEqual({ key: "esc", desc: "cancel", priority: 0 });
  });

  test("other keys do nothing", () => {
    const r = press(["x", "z", "C-d"]);
    expect(r.effects).toEqual([]);
    expect(r.state).toEqual(initState(spec));
  });

  test("a click moves the selection, a second click on it answers", () => {
    const a = reduce(initState(spec), { type: "click", index: 0 });
    expect(a.state.cursor).toBe(0);
    expect(a.effects).toEqual([]);
    expect(reduce(a.state, { type: "click", index: 0, select: true }).effects).toEqual([choice("y")]);
  });
});

describe("confirm danger", () => {
  test("in a danger dialog the choices that are not the default are danger", () => {
    expect(spec.choices.map((c) => isDanger(spec, c))).toEqual([true, false]);
    expect(isDanger({ ...spec, danger: false }, spec.choices[0] as never)).toBe(false);
  });

  test("an explicit danger flag on any choice replaces the guess", () => {
    const s: ConfirmSpec = {
      ...spec,
      choices: [
        { key: "y", label: "yes", danger: false },
        { key: "n", label: "no", danger: true },
      ],
    };
    expect(s.choices.map((c) => isDanger(s, c))).toEqual([false, true]);
  });
});

describe("confirm legend", () => {
  test("lists every choice, then move, enter, and cancel last (never dropped)", () => {
    expect(legendOf(spec)).toEqual([
      { key: "y", desc: "discard", priority: 1 },
      { key: "n", desc: "keep", priority: 1 },
      { key: "j/k", desc: "move", priority: 3 },
      { key: "enter", desc: "select", priority: 2 },
      { key: "esc/q", desc: "cancel", priority: 0 },
    ]);
  });

  test("every legend key is bound", () => {
    const both = [initState(spec), { ...initState(spec), cursor: 0 }];
    for (const k of ["y", "n", "j", "k", "return", "escape", "q"]) {
      const did = both.some((st) => {
        const r = reduce(st, { type: "key", key: k });
        return r.effects.length > 0 || r.state.cursor !== st.cursor;
      });
      expect(did).toBe(true);
    }
  });
});

describe("confirm colours", () => {
  const theme = loadThemeFile(join(import.meta.dir, "fixtures/theme_pinned.json"));
  const rowOf = (st: ReturnType<typeof initState>, label: string) => {
    const v = render(st, { w: 40, h: 12 }, theme);
    return v.rows.find((r) =>
      r
        .map((s) => s.t)
        .join("")
        .includes(label),
    ) as Row;
  };
  const segOf = (r: Row, text: string) => r.find((s) => s.t.includes(text)) as Row[number];

  test("the selected choice is a band; the other is not", () => {
    const st = initState(spec);
    expect(rowOf(st, "keep").every((s) => s.bg === theme.tokens.select_bg)).toBe(true);
    expect(rowOf(st, "discard").some((s) => s.bg === theme.tokens.select_bg)).toBe(false);
  });

  test("the destructive choice is drawn in the danger token, and keeps it on the band only where it reads", () => {
    const st = initState(spec);
    expect(segOf(rowOf(st, "discard"), "discard").fg).toBe(theme.tokens.danger);
    const on = reduce(st, { type: "key", key: "k" }).state;
    const fg = segOf(rowOf(on, "discard"), "discard").fg;
    const reads = contrast(theme.tokens.danger, theme.tokens.select_bg) >= theme.minContrast;
    expect(fg).toBe(reads ? theme.tokens.danger : theme.tokens.select_fg);
    expect(contrast(fg as string, theme.tokens.select_bg)).toBeGreaterThanOrEqual(theme.minContrast);
  });

  test("the title of a danger dialog is drawn in the danger token by the window's own chrome", () => {
    const top = chrome([], { w: 30, h: 3, title: "Discard", legend: [], theme, danger: true })[0] as Row;
    expect(top.find((s) => s.t.includes("Discard"))?.fg).toBe(theme.tokens.danger);
    const calm = chrome([], { w: 30, h: 3, title: "Discard", legend: [], theme })[0] as Row;
    expect(calm.find((s) => s.t.includes("Discard"))?.fg).toBe(theme.tokens.title);
  });
});

describe("confirm choice keys in their real case", () => {
  const upper: ConfirmSpec = {
    kind: "confirm",
    id: "c",
    title: "Start fresh?",
    lines: ["Load the last session?"],
    choices: [
      { key: "Y", label: "load it", default: true },
      { key: "N", label: "start fresh" },
      { key: "<Space>", label: "later" },
    ],
  };
  const theme = loadThemeFile(join(import.meta.dir, "fixtures/theme_pinned.json"));
  const text = (rows: Row[]) => rows.map((r) => r.map((s) => s.t).join(""));

  test("the rows show Y and N, not y and n; <Space> stays a word", () => {
    const rows = text(render(initState(upper), { w: 40, h: 6 }, theme).rows);
    expect(rows.some((l) => /^\s+Y\s+load it/.test(l))).toBe(true);
    expect(rows.some((l) => /^\s+N\s+start fresh/.test(l))).toBe(true);
    expect(rows.some((l) => /^\s+space\s+later/.test(l))).toBe(true);
  });

  test("the legend and the keys agree: Y answers, y does not", () => {
    expect(
      legendOf(upper)
        .map((i) => i.key)
        .slice(0, 3),
    ).toEqual(["Y", "N", "space"]);
    expect(reduce(initState(upper), { type: "key", key: "Y" }).effects).toEqual([choice("Y")]);
    expect(reduce(initState(upper), { type: "key", key: "y" }).effects).toEqual([]);
  });
});

describe("a confirm whose lines do not fit scrolls its body", () => {
  const names = Array.from({ length: 30 }, (_, i) => `• Row number ${i + 1}`);
  const long: ConfirmSpec = {
    kind: "confirm",
    id: "c",
    title: "Discard",
    danger: true,
    lines: ["30 marked rows:", ...names, "discard: this may lose work."],
    choices: [
      { key: "y", label: "discard" },
      { key: "n", label: "keep", default: true },
    ],
  };
  const theme = loadThemeFile(join(import.meta.dir, "fixtures/theme_pinned.json"));
  const H = 10;
  const start = () => initState(long, H);
  const shown = (s: ReturnType<typeof initState>) =>
    render(s, { w: 40, h: H }, theme).rows.map((r) =>
      r
        .map((x) => x.t)
        .join("")
        .trim(),
    );
  const go = (keys: string[], from = start()) => {
    let state = from;
    for (const key of keys) state = reduce(state, { type: "key", key }).state;
    return state;
  };

  test("j and k scroll the body, not the choices; every line can be reached and none is cut off by a cap", () => {
    const seen = new Set<string>();
    let s = start();
    for (let i = 0; i < 40; i++) {
      for (const l of shown(s)) seen.add(l);
      s = go(["j"], s);
    }
    for (const l of long.lines ?? []) expect(seen.has(l)).toBe(true);
    expect(s.cursor).toBe(1); // still on the default choice
    expect(shown(s).join("\n")).not.toContain("and 1 more");
  });

  test("it stops at the ends, k goes back, and the choices stay on screen with their keys", () => {
    expect(go(["k", "k"]).scroll).toBe(0);
    const end = go(Array(60).fill("j"));
    expect(end.scroll).toBe((long.lines?.length ?? 0) - (H - long.choices.length));
    expect(go(["j", "j", "k"]).scroll).toBe(1);
    const rows = shown(end);
    expect(rows.at(-1)).toMatch(/^n\s+keep/);
    expect(rows.at(-2)).toMatch(/^y\s+discard/);
    expect(rows.at(-3)).toBe("discard: this may lose work.");
    expect(reduce(end, { type: "key", key: "y" }).effects).toEqual([choice("y")]);
    expect(reduce(end, { type: "key", key: "return" }).effects).toEqual([choice("n")]);
  });

  test("the legend says j/k scroll while the body overflows, and j/k move when it fits", () => {
    expect(legendOf(long, H).find((i) => i.key === "j/k")?.desc).toBe("scroll");
    expect(legendOf(long, 100).find((i) => i.key === "j/k")?.desc).toBe("move");
    expect(legendOf(long).find((i) => i.key === "j/k")?.desc).toBe("move");
  });

  test("when it fits, j/k still move the choice and nothing scrolls", () => {
    const fit = initState(long, 100);
    expect(reduce(fit, { type: "key", key: "k" }).state.cursor).toBe(0);
    expect(reduce(fit, { type: "key", key: "j" }).state.scroll).toBe(0);
  });

  test("a resize (page) re-clamps the scroll", () => {
    const end = go(Array(60).fill("j"));
    const roomy = reduce(end, { type: "page", rows: 100 }).state;
    expect(roomy.scroll).toBe(0);
    expect(shown({ ...roomy, page: H }).length).toBe(H);
  });

  test("every row is exactly the window's size and the body is never cut mid-choice", () => {
    for (const s of [start(), go(["j", "j", "j"]), go(Array(60).fill("j"))]) {
      const rows = render(s, { w: 40, h: H }, theme).rows;
      expect(rows.length).toBe(H);
      for (const r of rows) expect(Bun.stringWidth(r.map((x) => x.t).join(""))).toBe(40);
    }
  });
});

describe("confirm fold_case (ui.confirm.yn and ync)", () => {
  const yn: ConfirmSpec = {
    kind: "confirm",
    id: "yn",
    fold_case: true,
    choices: [
      { key: "y", label: "yes" },
      { key: "n", label: "no", default: true },
      { key: "c", label: "cancel" },
    ],
  };
  const answer = (s: ConfirmSpec, key: string) => reduce(initState(s), { type: "key", key }).effects;

  test("a capital answers as its lowercase choice", () => {
    expect(answer(yn, "Y")).toEqual([choice("y")]);
    expect(answer(yn, "N")).toEqual([choice("n")]);
    expect(answer(yn, "C")).toEqual([choice("c")]);
  });
  test("a capital that is a choice of its own keeps its meaning", () => {
    const own: ConfirmSpec = {
      ...yn,
      choices: [
        { key: "Y", label: "always" },
        { key: "y", label: "yes" },
      ],
    };
    expect(answer(own, "Y")).toEqual([choice("Y")]);
    expect(answer(own, "y")).toEqual([choice("y")]);
  });
  test("without fold_case a capital does nothing", () => {
    expect(answer({ ...yn, fold_case: false }, "Y")).toEqual([]);
  });
  test("a letter that is no choice stays ignored", () => {
    expect(answer(yn, "X")).toEqual([]);
  });
});
