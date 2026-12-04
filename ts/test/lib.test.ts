import { describe, expect, test } from "bun:test";
import { mkdtempSync, readFileSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import * as colors from "../src/lib/colors.ts";
import { rank, score } from "../src/lib/fuzzy.ts";
import { commit, redo, start, undo } from "../src/lib/history.ts";
import { keyName } from "../src/lib/keys.ts";
import { clamp, scrollTop, tooSmall } from "../src/lib/layout.ts";
import { cellWidth, grid, NAV } from "../src/lib/legend.ts";
import { cycle, TRUECOLOR_ROW } from "../src/lib/options.ts";
import { C, CATEGORY_COLORS, levelColor, modeColor } from "../src/lib/palette.ts";
import { clip, fit, legendRows, paneHeader, rowText } from "../src/lib/rows.ts";
import { BASE_SCHEMA, loadSettings, saveSettings } from "../src/lib/settings.ts";
import { detectTruecolor, nearest256, paint, resolveTruecolor, settingsPath } from "../src/lib/truecolor.ts";

describe("colors and palette", () => {
  test("every colour is a distinct hex and a named variable", () => {
    const values = Object.values(colors);
    expect(values.length).toBeGreaterThan(20);
    for (const v of values) expect(v).toMatch(/^#[0-9A-F]{6}$/);
    expect(new Set(values).size).toBe(values.length);
  });
  test("palette.ts writes no hex literal: it only uses the named variables", () => {
    const src = readFileSync(join(import.meta.dir, "../src/lib/palette.ts"), "utf8");
    expect(src.replace(/\/\/.*$/gm, "")).not.toMatch(/#[0-9A-Fa-f]{6}/);
  });
  test("semantic colours resolve to colours.ts values", () => {
    expect(C.page).toBe(colors.slate900);
    expect(C.ok).toBe(colors.green400);
    expect(CATEGORY_COLORS).toHaveLength(12);
    expect(new Set(CATEGORY_COLORS).size).toBe(12);
    expect(modeColor("n")).toBe(colors.blue400);
    expect(modeColor("?")).toBe(C.grey);
    expect(levelColor("warn")).toBe(C.warn);
    expect(levelColor("info")).toBe(C.info);
  });
});

describe("truecolor", () => {
  test("detection, override order and snapping", () => {
    expect(detectTruecolor({ COLORTERM: "24bit" })).toBe(true);
    expect(detectTruecolor({})).toBe(false);
    expect(resolveTruecolor({ flag: false, saved: true, detected: true })).toBe(false);
    expect(resolveTruecolor({ saved: false, detected: true })).toBe(false);
    expect(resolveTruecolor({ detected: true })).toBe(true);
    expect(nearest256("#60A5FA")).toBe("#5fafff");
    expect(paint("#60A5FA", true)).toBe("#60A5FA");
    expect(paint("#60A5FA", false)).toBe("#5fafff");
    expect(paint(undefined, false)).toBeUndefined();
  });
  test("settings path takes the app name", () => {
    expect(settingsPath("my-app", { XDG_STATE_HOME: "/s", NVIM_APPNAME: "nv" })).toBe("/s/nv/my-app/tui.json");
    expect(settingsPath("my-app", { HOME: "/h" })).toBe("/h/.local/state/nvim/my-app/tui.json");
  });
});

describe("settings store", () => {
  test("round trips, validates and survives garbage", () => {
    const dir = mkdtempSync(join(tmpdir(), "otn-"));
    try {
      const env = { XDG_STATE_HOME: dir };
      expect(loadSettings("app", BASE_SCHEMA, env)).toEqual({});
      saveSettings("app", { truecolor: false, junk: 1 }, env);
      expect(loadSettings("app", BASE_SCHEMA, env)).toEqual({ truecolor: false });
      saveSettings("app", { truecolor: "yes" }, env);
      expect(loadSettings("app", BASE_SCHEMA, env)).toEqual({});
      expect(loadSettings("app", { n: "number" }, env)).toEqual({});
    } finally {
      rmSync(dir, { recursive: true, force: true });
    }
  });
  test("a save that cannot be written says where", () => {
    expect(() => saveSettings("app", {}, { XDG_STATE_HOME: "/proc/nope" })).toThrow(/could not save the options to/);
  });
});

describe("options, history, fuzzy, layout, keys", () => {
  test("cycle wraps both ways", () => {
    const s = { truecolor: true };
    expect(cycle(s, TRUECOLOR_ROW, 1).truecolor).toBe(false);
    expect(cycle(cycle(s, TRUECOLOR_ROW, 1), TRUECOLOR_ROW, 1).truecolor).toBe(true);
    expect(cycle(s, TRUECOLOR_ROW, -1).truecolor).toBe(false);
  });
  test("undo and redo over any document type", () => {
    let h = start("a");
    h = commit(h, "b");
    h = commit(h, "c");
    expect(undo(undo(h)).present).toBe("a");
    expect(redo(undo(h)).present).toBe("c");
    expect(undo(start(0)).present).toBe(0);
    expect(commit(h, "c")).toBe(h);
  });
  test("fuzzy ranks consecutive and word-start matches first", () => {
    expect(score("zz", "abc")).toBeNull();
    expect(rank("fb", ["foobar", "fb", "xfxb"], (s) => s)[0]).toBe("fb");
  });
  test("layout helpers", () => {
    expect(clamp(5, 0, 3)).toBe(3);
    expect(scrollTop(50, 100, 10)).toBe(45);
    expect(scrollTop(2, 5, 10)).toBe(0);
    expect(tooSmall({ w: 10, h: 10 }, { w: 20, h: 5 })).toBe(true);
  });
  test("key names are the characters typed", () => {
    expect(keyName({ name: "j", sequence: "j" })).toBe("j");
    expect(keyName({ name: "d", sequence: "\x04", ctrl: true })).toBe("C-d");
    expect(keyName({ name: "G", sequence: "G", shift: true })).toBe("G");
    expect(keyName({ name: "enter", sequence: "\r" })).toBe("return");
    expect(keyName({ name: "x", sequence: "x", meta: true })).toBe("A-x");
    expect(keyName({ name: "x", sequence: "X", meta: true, shift: true })).toBe("A-X");
    expect(keyName({ name: "enter", sequence: "\x1b\r", meta: true })).toBe("A-return");
    expect(keyName({ name: "escape", sequence: "\x1b", meta: true })).toBeNull();
  });
});

describe("rows and legend", () => {
  test("fit pads and clips to exactly the width", () => {
    expect(rowText(fit([{ t: "abc" }], 6))).toBe("abc   ");
    expect(rowText(fit([{ t: "abcdefgh" }], 5))).toBe("abcd…");
    expect(clip("abc", 0)).toBe("");
  });
  test("pane header keeps title left, note right, one width", () => {
    const t = rowText(paneHeader("Docs", "3/9", 30, true, C.left));
    expect(t.length).toBe(30);
    expect(t.startsWith(" Docs")).toBe(true);
    expect(t.trimEnd().endsWith("3/9")).toBe(true);
  });
  test("legend grid fills column by column and rows fit the width", () => {
    const g = grid(NAV, 80);
    expect(g.cell).toBe(cellWidth(NAV));
    expect(g.cells.flat().filter(Boolean)).toHaveLength(NAV.length);
    for (const r of legendRows(NAV, 80)) expect(rowText(r).length).toBe(80);
    expect(grid(NAV, 10).cols).toBe(1);
  });
});
