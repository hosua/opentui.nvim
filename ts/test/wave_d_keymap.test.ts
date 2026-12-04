// Wave D: the list laid out like keymap-helper's own renderer. The golden frames in
// fixtures/keymap_frames are that renderer's output for the fixture in keymap_list.json (generated
// from keymap-helper's tests/fixtures/list_state.lua) at 100, 140 and 200 columns; the core's frame
// at the same window width must be the same text, line for line.
import { describe, expect, test } from "bun:test";
import { readFileSync } from "node:fs";
import { join } from "node:path";
import { rowText } from "../src/lib/rows.ts";
import { wrapIntro } from "../src/lib/ui/section_list/intro.ts";
import { initState, type ListSpec, reduce, stops } from "../src/lib/ui/section_list/model.ts";
import { render } from "../src/lib/ui/section_list/view.ts";
import { fx, theme } from "./helpers/wave_b.ts";

const spec = fx<ListSpec>("keymap_list.json");
const golden = (name: string) => {
  const lines = readFileSync(join(import.meta.dir, "fixtures/keymap_frames", `${name}.txt`), "utf8")
    .trimEnd()
    .split("\n");
  const w = Number(lines.pop()?.replace("WIDTH ", ""));
  return { w, lines };
};
const frame = (s: ListSpec, w: number, st = initState(s, 60)) => render(st, { w, h: 60 }, theme).rows.map((r) => rowText(r).trimEnd());
/** The frame without its blank tail, which the golden files do not have. */
const body = (lines: string[]) => {
  const out = [...lines];
  while (out.length > 0 && out[out.length - 1] === "") out.pop();
  return out;
};

describe("the keymap list frame equals the old renderer's", () => {
  for (const cols of [100, 140, 200]) {
    for (const c of ["auto", "1"]) {
      test(`${c === "auto" ? "two columns when there is room" : "one column"} at ${cols} columns`, () => {
        const g = golden(`${cols}-${c}`);
        const s: ListSpec = { ...spec, columns: c === "auto" ? "auto" : 1 };
        expect(body(frame(s, g.w))).toEqual(g.lines);
      });
    }
  }
});

describe("the pieces", () => {
  test("a group title is a cursor stop and a J/K header stop; ⏎ on it folds the section", () => {
    const st = initState(spec, 60);
    const list = stops(st).map((x) => x.row ?? x.group ?? x.section);
    expect(list.slice(0, 7)).toEqual(["intro", "s1", "1:1", "1:1:1", "1:1:2", "1:1:3", "1:1:4"]);
    const afterHeader = reduce(st, { type: "key", key: "j" }).state; // s1
    const g1 = reduce(afterHeader, { type: "key", key: "j" }).state;
    expect(g1.cursor).toEqual({ section: "s1", group: "1:1" });
    const down = reduce(g1, { type: "key", key: "J" }).state; // next header: the second group title
    expect(down.cursor).toEqual({ section: "s1", group: "1:2" });
    const folded = reduce(g1, { type: "key", key: "return" }).state;
    expect(folded.collapsed.s1).toBe(true);
    expect(folded.cursor).toEqual({ section: "s1" });
  });

  test("the header count is the rows only, never the group titles", () => {
    const text = frame(spec, 120, initState({ ...spec, columns: 1 }, 60)).join("\n");
    expect(text).toContain("▾ Custom (9)  ·  lua/mappings.lua");
    expect(text).toContain("▾ Plugins (6)  ·  set by plugins");
    expect(text).toContain("▸ Default (5)  ·  everything else with a description");
  });

  test("intro: the title, the collapsed start, no blank line inside", () => {
    const text = frame({ ...spec, columns: 1 }, 120).join("\n");
    expect(text).toContain("  ▾ How to read this list");
    const folded = frame({ ...spec, columns: 1, intro_collapsed: true }, 120);
    expect(folded[0]).toContain("▸ How to read this list");
    expect(folded.join("\n")).not.toContain("<leader>       ␣");
  });

  test("intro wraps at the separators, the next line hangs under the label, nothing breaks inside a word", () => {
    const lines = spec.intro ?? [];
    const narrow = wrapIntro(lines, 40, 4).map((l) => l.map((x) => x.t).join(""));
    // lines with break points fit; the leader line has none and is clipped by the window
    for (const l of narrow.filter((x) => /^(Modes|Keys|\s{8})/.test(x))) expect(4 + Bun.stringWidth(l)).toBeLessThanOrEqual(39);
    const modes = narrow.filter((l) => /^(Modes|\s{8})/.test(l));
    expect(modes.length).toBeGreaterThan(3);
    expect(narrow.join("\n")).toContain("visual+select");
    for (const l of modes.slice(1)) expect(l.startsWith(" ".repeat(8))).toBe(true);
  });

  test("a key longer than lhs_max is cut with an ellipsis; one column for all open sections", () => {
    const long: ListSpec = {
      ...spec,
      columns: 1,
      sections: [
        {
          id: "a",
          title: "A",
          rows: [
            { id: "1", mode: "n", lhs: "<leader>very-long-key-sequence-here", label: "one" },
            { id: "2", mode: "n", lhs: "x", label: "two" },
          ],
        },
        { id: "b", title: "B", rows: [{ id: "3", mode: "n,x", lhs: "<C-s>", label: "three" }] },
      ],
      intro: [],
    };
    const lines = frame(long, 80);
    const row1 = lines.find((l) => l.includes("one")) ?? "";
    const row3 = lines.find((l) => l.includes("three")) ?? "";
    expect(row1).toContain("<leader>very-long-key…");
    // the label starts in the same cell in every section
    expect(row1.indexOf("one")).toBe(row3.indexOf("three"));
    expect(row1.indexOf("one")).toBe(4 + 5 + 1 + 22 + 1);
  });

  test("a label is cut to 24 cells before two columns give up (140 columns stay two)", () => {
    const g = golden("140-auto");
    const f = body(frame(spec, g.w));
    const header = f.find((l) => l.includes("▾ Custom")) ?? "";
    expect(header).toContain("▾ Plugins");
    // and the long labels are clipped, not wrapped, in their column
    expect(f.some((l) => l.includes("…"))).toBe(true);
  });

  test("window width never changes the order of the stops", () => {
    const a = stops(initState(spec, 60)).map((x) => x.row ?? x.group ?? x.section);
    const b = stops(initState({ ...spec, columns: 1 }, 60)).map((x) => x.row ?? x.group ?? x.section);
    expect(a).toEqual(b);
  });

  test("a selected group title lights its group and not the others", () => {
    const st = reduce(reduce(initState({ ...spec, columns: 1 }, 60), { type: "key", key: "j" }).state, { type: "key", key: "j" }).state;
    const rows = render(st, { w: 100, h: 60 }, theme).rows;
    const bgOf = (needle: string) => rows.find((r) => rowText(r).includes(needle))?.find((s) => s.t.trim() !== "")?.bg;
    expect(bgOf("enter command mode")).toBe(theme.tokens.bg === undefined ? undefined : bgOf("save the file"));
    expect(bgOf("enter command mode")).not.toBe(bgOf("split vertically"));
  });
});

import { bindings } from "../src/lib/ui/section_list/keytable.ts";

describe("legend drift on a grouped, inline list", () => {
  const sp: ListSpec = { ...spec, has_on_select: true, select_desc: "jump" };
  const start = () => {
    // on a row, with a search committed, so every conditional key is live
    let st = initState(sp, 60);
    for (const k of ["j", "j", "j"]) st = reduce(st, { type: "key", key: k }).state;
    return { ...st, nav: { ...st.nav, query: "n" } };
  };
  const did = (key: string) => {
    const base = start();
    const r = reduce(base, { type: "key", key });
    return JSON.stringify(r.state) !== JSON.stringify(base) || r.effects.length > 0;
  };

  test("every key the legend lists does something here", () => {
    for (const b of bindings(sp, true).binds) {
      for (const key of Object.keys(b.keys)) {
        if (key.length === 2 && key.startsWith("z")) continue;
        if (["l", "g"].includes(key)) continue;
        expect(did(key), `${b.label} binds ${key}`).toBe(true);
      }
    }
  });

  test("⏎ is listed with the plugin's word", () => {
    expect(bindings(sp, false).binds.find((b) => b.label === "enter")?.desc).toBe("jump");
  });
});

import { contrast, makeTheme } from "../src/lib/theme.ts";
import { scopeBg } from "../src/lib/ui/section_list/view.ts";

describe("the scope band stays readable", () => {
  test("every text token reads on it at the guard's ratio, on a theme where select_bg is loud", () => {
    const loud = makeTheme({ ...theme.tokens, bg: "#191828", select_bg: "#62816e", select_fg: "#000000" });
    const bg = scopeBg(loud);
    for (const c of [loud.tokens.label, loud.tokens.desc, loud.tokens.key, loud.tokens.mode, loud.tokens.section]) {
      if (bg) expect(contrast(c, bg)).toBeGreaterThanOrEqual(loud.minContrast);
    }
  });

  test("a theme with no quiet step gets no band at all", () => {
    const stark = makeTheme({
      ...theme.tokens,
      bg: "#000000",
      label: "#777777",
      desc: "#777777",
      key: "#777777",
      mode: "#777777",
      section: "#777777",
      dim: "#777777",
      select_bg: "#ffffff",
    });
    expect(scopeBg(stark)).toBeUndefined();
  });

  test("the pinned theme gets one", () => {
    expect(scopeBg(theme)).toBeDefined();
  });
});
