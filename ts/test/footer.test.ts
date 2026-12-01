import { describe, expect, test } from "bun:test";
import { footerFit, footerItems, footerKey, footerWidth, type LegendItem, NAV, PICKER } from "../src/lib/legend.ts";

const text = (items: readonly LegendItem[]) => items.map(([k, d]) => `${k} ${d}`).join("  ");
const SET: LegendItem[] = [
  ["j k", "move"],
  ["space", "mark"],
  ["m", "move to..."],
  ["w", "save"],
  ["q", "quit"],
];

describe("footer helpers", () => {
  test("footerKey writes icons, never <CR> or <Space>", () => {
    expect(footerKey("enter")).toBe("⏎");
    expect(footerKey("S-enter")).toBe("⇧⏎");
    expect(footerKey("up down")).toBe("↑ ↓");
    expect(footerKey("j k")).toBe("j k");
    expect(text(footerItems(PICKER))).not.toMatch(/<CR>|<Space>/);
  });

  test("footerWidth is the cells of ` key desc  key desc `", () => {
    expect(footerWidth([])).toBe(0);
    expect(footerWidth([["q", "quit"]])).toBe(1 + 1 + 4 + 2);
    expect(
      footerWidth([
        ["q", "quit"],
        ["w", "save"],
      ]),
    ).toBe(6 + 6 + 2 + 2);
    expect(footerWidth([["⏎", "go"]])).toBe(1 + 1 + 2 + 2);
  });

  for (const cols of [20, 40, 60, 80, 160]) {
    test(`footerFit keeps order, fits, and keeps the last entry at ${cols} columns`, () => {
      for (const items of [SET, NAV, PICKER]) {
        const out = footerFit(items, cols);
        const all = footerItems(items);
        const last = all.at(-1) as LegendItem;
        if (out.length > 1) expect(footerWidth(out)).toBeLessThanOrEqual(cols - 4);
        expect(out.at(-1)).toEqual(last);
        let at = -1;
        for (const it of out) {
          const i = all.findIndex((a) => a[0] === it[0] && a[1] === it[1]);
          expect(i).toBeGreaterThan(at);
          at = i;
        }
      }
    });
  }

  test("everything is listed when there is room", () => {
    expect(footerFit(SET, 200)).toEqual(footerItems(SET));
  });

  test("the default drops from the end backwards and never drops the last entry", () => {
    expect(footerFit(SET, 4).map((i) => i[1])).toEqual(["quit"]);
    const out = footerFit(SET, 36).map((i) => i[0]);
    expect(out[0]).toBe("j k");
    expect(out.at(-1)).toBe("q");
    expect(out).not.toContain("w");
  });

  test("dropOrder names what goes first", () => {
    const all = footerWidth(footerItems(SET));
    const out = footerFit(SET, all + 4 - 1, ["space"]).map((i) => i[1]);
    expect(out).toEqual(["move", "move to...", "save", "quit"]);
    // a dropOrder entry naming the last entry is ignored
    expect(footerFit(SET, 4, ["q"]).map((i) => i[1])).toEqual(["quit"]);
  });
});
