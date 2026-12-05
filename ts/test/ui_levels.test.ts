// Levels, the legend style and the keys table on the dialogs, as the window's own chrome draws
// them (standalone rows; inside Neovim the float draws the same). Three themes pinned in
// fixtures/themes, so no colour here is written in a test.
import { describe, expect, test } from "bun:test";
import { join } from "node:path";
import { DEFAULT_LEGEND_STYLE, footerFit, type LegendStyle, legendStyleFromMount, styleKey } from "../src/lib/legend.ts";
import { type Row, rowText } from "../src/lib/rows.ts";
import { contrast, loadThemeFile } from "../src/lib/theme.ts";
import { withKeys } from "../src/lib/ui/useDialog.ts";
import { chrome, type Level, levelToken, titleText } from "../src/lib/ui/window_view.ts";

const themes = Object.fromEntries(
  ["catppuccin", "ashes", "one_light"].map((n) => [n, loadThemeFile(join(import.meta.dir, `fixtures/themes/${n}.json`))]),
);
const LEVELS: Level[] = ["plain", "info", "warn", "danger", "ok"];
const legend = [
  { key: "y", desc: "discard", priority: 1 },
  { key: "enter", desc: "select", priority: 2 },
  { key: "esc/q", desc: "cancel", priority: 0 },
];
const text = (r: Row) => rowText(r);
const lines = (o: Partial<Parameters<typeof chrome>[1]> & { theme: (typeof themes)[string] }) =>
  chrome([], { w: 60, h: 3, title: "Heads up", legend, ...o });

describe("levels in the chrome", () => {
  for (const [name, theme] of Object.entries(themes)) {
    test(`${name}: each level colours the title by its token and the glyph comes from the icons`, () => {
      for (const level of LEVELS) {
        const top = lines({ theme, level })[0] as Row;
        const seg = top.find((s) => s.t.includes("Heads up"));
        expect(seg?.fg).toBe(theme.tokens[levelToken(level)]);
        const glyph = level === "warn" ? "⚠" : level === "danger" ? "✖" : "";
        expect(text(top).includes(glyph ? `${glyph} Heads up` : " Heads up ")).toBe(true);
        if (glyph) expect(text(top)).toContain(glyph);
      }
    });

    test(`${name}: the meaning colours read as a title (4.5:1 on the page)`, () => {
      for (const level of ["info", "warn", "danger", "ok"] as const) {
        expect(contrast(theme.tokens[level], theme.tokens.bg)).toBeGreaterThanOrEqual(4.5);
      }
    });
  }

  test("danger: true is level danger", () => {
    const theme = themes.catppuccin as (typeof themes)[string];
    expect(text(lines({ theme, danger: true })[0] as Row)).toBe(text(lines({ theme, level: "danger" })[0] as Row));
  });

  test("the glyphs are the icons the Lua config sends; an empty one draws none", () => {
    expect(titleText("Quit", "warn", { warn: "!" })).toBe("! Quit");
    expect(titleText("Quit", "warn", { warn: "" })).toBe("Quit");
    expect(titleText("Quit", "plain", { warn: "!" })).toBe("Quit");
    expect(titleText("", "danger")).toBe("✖");
  });
});

describe("legend position, separator and icons", () => {
  const theme = themes.ashes as (typeof themes)[string];
  const bottomOf = (rows: Row[]) => text(rows[rows.length - 1] as Row);
  const style = (o: Partial<LegendStyle>): LegendStyle => ({ ...DEFAULT_LEGEND_STYLE, ...o });

  for (const [name, t] of Object.entries(themes)) {
    test(`${name}: bottom puts the legend in the bottom border, top in the top border, none nowhere`, () => {
      const bottom = lines({ theme: t, legendStyle: style({ position: "bottom" }) });
      expect(bottomOf(bottom)).toContain("y discard");
      expect(text(bottom[0] as Row)).not.toContain("discard");
      const top = lines({ theme: t, legendStyle: style({ position: "top" }) });
      expect(text(top[0] as Row)).toContain("Heads up");
      expect(text(top[0] as Row)).toContain("y discard");
      expect(bottomOf(top)).not.toContain("discard");
      const none = lines({ theme: t, legendStyle: style({ position: "none" }) });
      expect(text(none[0] as Row)).not.toContain("discard");
      expect(bottomOf(none)).not.toContain("discard");
      expect(bottomOf(none)).toMatch(/^╰─+╯$/);
    });
  }

  test("every row keeps the window's width, in all three positions", () => {
    for (const position of ["bottom", "top", "none"] as const) {
      for (const w of [40, 80, 200]) {
        for (const r of chrome([], { w, h: 3, title: "Heads up", legend, theme, legendStyle: style({ position }) })) {
          expect([...text(r)].length).toBe(w);
        }
      }
    }
  });

  test("icons on writes ⏎, icons off writes Enter", () => {
    const items = [
      { key: "⏎", desc: "select", priority: 1 },
      { key: "␣", desc: "mark", priority: 1 },
      { key: "q", desc: "close", priority: 0 },
    ];
    const on = chrome([], { w: 60, h: 3, title: "T", legend: items, theme, legendStyle: style({ icons: true }) });
    expect(bottomOf(on)).toContain("⏎ select");
    expect(bottomOf(on)).toContain("␣ mark");
    const off = chrome([], { w: 60, h: 3, title: "T", legend: items, theme, legendStyle: style({ icons: false }) });
    expect(bottomOf(off)).toContain("Enter select");
    expect(bottomOf(off)).toContain("Space mark");
  });

  test("the separator sits between entries and the fit counts it", () => {
    const wide = chrome([], { w: 60, h: 3, title: "T", legend, theme, legendStyle: style({ separator: " | " }) });
    expect(bottomOf(wide)).toContain("y discard | ⏎ select | esc/q cancel");
    const items = legend.map((i) => [i.key, i.desc] as const);
    expect(footerFit(items, 30, [], style({ separator: "          " })).length).toBeLessThan(3);
  });

  test("a narrow top legend drops entries before the title loses a letter", () => {
    const rows = chrome([], { w: 30, h: 3, title: "Heads up", legend, theme, legendStyle: style({ position: "top" }) });
    expect(text(rows[0] as Row)).toContain("Heads up");
    expect(text(rows[0] as Row)).toContain("cancel");
  });

  test("the mount message's legend becomes a style; junk becomes the default", () => {
    expect(legendStyleFromMount({ position: "top", separator: " | ", icons: false })).toEqual({
      position: "top",
      separator: " | ",
      icons: false,
    });
    expect(legendStyleFromMount({ position: "left", icons: 3 })).toEqual(DEFAULT_LEGEND_STYLE);
    expect(legendStyleFromMount(undefined)).toEqual(DEFAULT_LEGEND_STYLE);
  });

  test("styleKey turns icons back into names", () => {
    expect(styleKey("⇧⏎", false)).toBe("S-Enter");
    expect(styleKey("↑/↓", false)).toBe("Up/Down");
    expect(styleKey("j/k", false)).toBe("j/k");
    expect(styleKey("⏎", true)).toBe("⏎");
  });
});

describe("keys on a dialog", () => {
  const keys = [
    { key: "<C-s>", desc: "save all", action: "save", priority: 2 },
    { key: "D", desc: "discard", action: "discard" },
  ];
  test("the spec's keys join the legend before its last entry", () => {
    const merged = withKeys(legend, keys);
    expect(merged.map((i) => i.key)).toEqual(["y", "enter", "<C-s>", "D", "esc/q"]);
    expect(merged[2]?.priority).toBe(2);
    expect(merged[3]?.priority).toBe(1);
    expect(merged[4]?.key).toBe("esc/q");
  });
  test("no keys, no change", () => {
    expect(withKeys(legend, undefined)).toBe(legend);
    expect(withKeys(legend, [])).toBe(legend);
  });
});

describe("rules.centered_title", () => {
  const top = (centered?: boolean) =>
    rowText(
      chrome([], {
        w: 30,
        h: 2,
        title: "Title",
        legend,
        theme: themes.catppuccin as (typeof themes)[string] & object,
        legendStyle: { ...DEFAULT_LEGEND_STYLE, ...(centered === undefined ? {} : { centered }) },
      })[0] as Row,
    );

  test("the title is centred by default", () => {
    expect(top()).toBe(`╭${"─".repeat(10)} Title ${"─".repeat(11)}╮`);
  });

  test("off alone: it starts at the left corner, the rest of the frame is unchanged", () => {
    expect(top(false)).toBe(`╭ Title ${"─".repeat(21)}╮`);
  });

  test("a mount carries it in settings.rules", () => {
    expect(legendStyleFromMount(undefined, { centered_title: false }).centered).toBe(false);
    expect(legendStyleFromMount(undefined, { centered_title: true }).centered).toBeUndefined();
    expect(legendStyleFromMount(undefined, undefined)).toEqual(DEFAULT_LEGEND_STYLE);
    expect(legendStyleFromMount({ position: "none" }, { centered_title: false })).toEqual({
      ...DEFAULT_LEGEND_STYLE,
      position: "none",
      centered: false,
    });
  });
});
