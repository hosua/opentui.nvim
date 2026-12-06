// Text drawn for a search match reads at the theme's contrast, in every pinned theme and in a
// latte-like one whose `match` token is a raw yellow (the Search background, 2.1:1 on its page).
import { describe, expect, test } from "bun:test";
import { readFileSync } from "node:fs";
import { join } from "node:path";
import { contrast, loadThemeFile, matchColor, onMatch } from "../src/lib/theme.ts";
import { inline } from "../src/lib/ui/preview/markdown.ts";
import { initState, type ListSpec, reduce } from "../src/lib/ui/section_list/model.ts";
import { render } from "../src/lib/ui/section_list/view.ts";

const dir = join(import.meta.dir, "fixtures");
const spec = JSON.parse(readFileSync(join(dir, "list_demo.json"), "utf8")) as ListSpec;
const names = ["ashes", "catppuccin", "one_light", "latte_raw"];

describe.each(names)("match colours in %s", (name) => {
  const theme = loadThemeFile(name === "latte_raw" ? join(dir, "theme_latte_raw.json") : join(dir, "themes", `${name}.json`));
  const k = theme.tokens;
  const min = theme.minContrast;

  test("the match colour reads on the page and on the selection band", () => {
    expect(contrast(matchColor(theme), k.bg)).toBeGreaterThanOrEqual(min);
    expect(contrast(matchColor(theme, k.select_bg), k.select_bg)).toBeGreaterThanOrEqual(min);
  });

  test("text drawn on the match background reads", () => {
    expect(contrast(onMatch(theme), k.match)).toBeGreaterThanOrEqual(min);
  });

  for (const mode of [undefined, "filter" as const]) {
    test(`matched row cells in a list (${mode ?? "jump"} search)`, () => {
      const s: ListSpec = { ...spec, search: true, search_mode: mode };
      let st = initState(s);
      for (const key of ["/", ..."loc", "return"]) st = reduce(st, { type: "key", key }).state;
      const rows = render(st, { w: 80, h: 28 }, theme).rows;
      let cells = 0;
      for (const row of rows)
        for (const seg of row) {
          if (!/loc/i.test(seg.t)) continue;
          cells++;
          if (seg.bg === k.select_bg) continue; // the selected row is drawn in select_fg
          expect(contrast(seg.fg ?? k.fg, seg.bg ?? k.bg)).toBeGreaterThanOrEqual(min);
        }
      expect(cells).toBeGreaterThan(0);
    });
  }

  test("inline code in a preview reads on the page", () => {
    const code = inline("a `code` b", k).find((x) => x.t === "code");
    expect(contrast(code?.fg ?? k.fg, k.bg)).toBeGreaterThanOrEqual(min);
  });
});
