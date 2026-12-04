// Theme tokens on the TS side: defaults, merging, token files, and what the list view paints with
// them (meaning colours, the selection band, the transparent case, the 256-colour snap).
import { describe, expect, test } from "bun:test";
import { readFileSync } from "node:fs";
import { join } from "node:path";
import { rowText, type Seg } from "../src/lib/rows.ts";
import {
  contrast,
  DEFAULT_THEME,
  DEFAULT_TOKENS,
  loadThemeFile,
  makeTheme,
  TOKEN_NAMES,
  themeFromMessage,
  tokenColor,
} from "../src/lib/theme.ts";
import { nearest256, paint } from "../src/lib/truecolor.ts";
import { initState, type ListSpec } from "../src/lib/ui/section_list/model.ts";
import { render } from "../src/lib/ui/section_list/view.ts";

const FIX = join(import.meta.dir, "fixtures");
const spec = JSON.parse(readFileSync(join(FIX, "list_demo.json"), "utf8")) as ListSpec;
const pinned = loadThemeFile(join(FIX, "theme_pinned.json"));

const seg = (rows: Seg[][], text: string): Seg => {
  for (const r of rows) for (const s of r) if (s.t.includes(text)) return s;
  throw new Error(`no segment with ${text}`);
};

describe("theme tokens", () => {
  test("the default dark palette covers every token", () => {
    for (const n of TOKEN_NAMES) expect(DEFAULT_TOKENS[n]).toMatch(/^#[0-9a-f]{6}$/i);
    expect(DEFAULT_THEME.transparent).toBe(false);
  });

  test("a partial token map falls back to the defaults; bad values and unknown names are ignored", () => {
    const t = makeTheme({ bg: "#000000", fg: "red", nonsense: "#ffffff" } as Record<string, string>);
    expect(t.tokens.bg).toBe("#000000");
    expect(t.tokens.fg).toBe(DEFAULT_TOKENS.fg);
    expect((t.tokens as Record<string, string>).nonsense).toBeUndefined();
  });

  test("a mount or theme message becomes a theme; transparent and truecolor come along", () => {
    const t = themeFromMessage({ tokens: { danger: "#ff0000" }, transparent: true, truecolor: false });
    expect(t.tokens.danger).toBe("#ff0000");
    expect(t.transparent).toBe(true);
    expect(t.truecolor).toBe(false);
  });

  test("a token file may be the full object or just the map; the pinned file loads", () => {
    expect(pinned.tokens.bg).toBe("#1a1b26");
    expect(pinned.truecolor).toBe(true);
  });

  test("tokenColor resolves meaning names and falls back for unknown ones", () => {
    expect(tokenColor(pinned, "danger")).toBe("#f7768e");
    expect(tokenColor(pinned, "nope")).toBe(pinned.tokens.label);
  });
});

describe("what the list paints", () => {
  const view = (theme = pinned, s = spec) => render(initState(s, 20), { w: 100, h: 30 }, theme).rows;

  test("meaning rows use the danger/warn/ok/info tokens, not fixed colours", () => {
    const rows = view();
    expect(seg(rows, "danger").fg).toBe(pinned.tokens.danger);
    expect(seg(rows, "warning").fg).toBe(pinned.tokens.warn);
    expect(seg(rows, "success").fg).toBe(pinned.tokens.ok);
    expect(seg(rows, "notice").fg).toBe(pinned.tokens.info);
  });

  test("a new theme repaints with the new tokens", () => {
    const red = makeTheme({ danger: "#010203" }, {});
    expect(seg(view(red), "danger").fg).toBe("#010203");
  });

  test("the cursor row is a band in select_bg across the whole cell; other rows never use it", () => {
    const rows = render(initState(spec, 20), { w: 60, h: 30 }, pinned).rows;
    const first = rows[0] as Seg[];
    expect(first.every((s) => s.bg === pinned.tokens.select_bg)).toBe(true);
    expect(rowText(first)).toHaveLength(60);
    const other = rows[1] as Seg[];
    expect(other.every((s) => s.bg === undefined || s.bg === pinned.tokens.bg)).toBe(true); // the window's own box carries the page colour
  });

  test("every segment of the selected header or item uses the selection pair", () => {
    const sb = pinned.tokens.select_bg;
    const theme = makeTheme({ ...pinned.tokens, danger: sb, warn: sb, ok: sb, info: sb });
    const st = initState({ ...spec, columns: 1 });
    for (const [cursor, label] of [
      [{ section: "meaning" }, "▾ Meaning colours"],
      [{ section: "meaning", row: "m1" }, "deletes, discards"],
      [{ section: "keys", row: "k1" }, "<leader>gd"],
    ] as const) {
      const v = render({ ...st, cursor, marked: ["m1"] }, { w: 60, h: 30 }, theme);
      const selected = v.rows[v.cursorLine] as Seg[];
      expect(rowText(selected)).toContain(label);
      expect(selected.every((s) => s.fg === theme.tokens.select_fg && s.bg === theme.tokens.select_bg)).toBe(true);
    }
  });

  test("a meaning colour keeps its hue on the selected row only while it reads on the band", () => {
    const st = { ...initState({ ...spec, columns: 1 }), cursor: { section: "meaning", row: "m1" } };
    const label = (t: typeof pinned) => {
      const v = render(st, { w: 60, h: 30 }, t);
      return (v.rows[v.cursorLine] as Seg[]).find((s) => s.t.includes("danger")) as Seg;
    };
    expect(contrast(pinned.tokens.danger, pinned.tokens.select_bg)).toBeGreaterThanOrEqual(4.5);
    expect(label(pinned).fg).toBe(pinned.tokens.danger);
    const poor = makeTheme({ ...pinned.tokens, danger: "#3a4058" });
    expect(label(poor).fg).toBe(poor.tokens.select_fg);
    expect(label(makeTheme({ ...pinned.tokens, danger: "#3a4058" }, { minContrast: 1 })).fg).toBe("#3a4058");
    expect((label(pinned) as Seg & { meaning?: boolean }).meaning).toBeUndefined();
  });

  test("transparent: no page background anywhere, the selection band is still drawn", () => {
    const t = makeTheme(pinned.tokens, { transparent: true });
    const rows = render(initState(spec, 20), { w: 60, h: 30 }, t).rows;
    expect((rows[0] as Seg[]).every((s) => s.bg === t.tokens.select_bg)).toBe(true);
    for (const r of rows.slice(1)) expect(r.every((s) => s.bg === undefined)).toBe(true);
  });

  test("the 256-colour path snaps every token to the xterm palette", () => {
    for (const n of TOKEN_NAMES) {
      const hex = pinned.tokens[n];
      expect(paint(hex, true)).toBe(hex);
      expect(paint(hex, false)).toBe(nearest256(hex));
    }
  });
});
