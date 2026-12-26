// The off-screen text of a chunk (md_text.ts) must be where the page draws it: every run, link and heading is checked
// against the frame of the real renderer.
import { afterEach, describe, expect, test } from "bun:test";
import { MarkdownRenderable, SyntaxStyle } from "@opentui/core";
import { createTestRenderer } from "@opentui/core/testing";
import { cellsOn, cellWidth, pieces, slugOf, TextMeasurer } from "../src/lib/md_text.ts";

const SRC = [
  "# A **b** [toc](#x)",
  "",
  "Some long paragraph [the guide](guide.md) with 日本 text that wraps over https://example.com/abc and <https://foo.bar> more words [ref][r]",
  "",
  "| a | mid | right |",
  "|---|:-:|--:|",
  "| 1 | [x](#y) `c` | 日本 |",
  "| long cell text here that wraps | more text in this cell to wrap | z |",
  "",
  "- [ ] one",
  "  - two [l](z)",
  "- three",
  "",
  "1. num",
  "",
  "> quote [q](u)",
  ">",
  "> ## In a quote",
  "",
  "```js",
  "let a = 1",
  "\tlet b = 'é' + a + a + a + a + a + a + a + a + a + a + a",
  "```",
  "",
  '<a name="spot"></a>',
  "",
  "Setext *title*",
  "---",
  "",
  "[r]: http://ref",
].join("\n");

const PLAIN = { highlightOnce: async () => ({ highlights: [] }) } as never;
let done: (() => void) | undefined;
afterEach(() => done?.());

async function both(src: string, width: number) {
  const { renderer, renderOnce, captureCharFrame } = await createTestRenderer({ width, height: 80 });
  done = () => renderer.destroy();
  const style = SyntaxStyle.fromStyles({}, (renderer as unknown as { nativeScene: never }).nativeScene);
  const m = new TextMeasurer({ renderer, style, width, paddingX: 1 });
  const chunk = m.measure(src);
  const again = m.measure(src);
  m.close();
  renderer.root.add(
    new MarkdownRenderable(renderer, { content: src, syntaxStyle: style, conceal: true, paddingX: 1, width, treeSitterClient: PLAIN }),
  );
  await renderOnce();
  await renderOnce();
  return { chunk, again, lines: captureCharFrame().split("\n") };
}

/** The text drawn in the cells from `col` on. */
function drawnAt(line: string, col: number, text: string): string {
  let at = 0;
  let w = 0;
  while (w < col && at < line.length) w += cellWidth(line[at++] as string);
  return line.slice(at, at + text.length);
}

describe("the text of a chunk", () => {
  for (const width of [40, 57, 100])
    test(`every character is where the page draws it (${width} columns)`, async () => {
      const { chunk, again, lines } = await both(SRC, width);
      expect(again).toEqual(chunk);
      expect(chunk.runs.length).toBeGreaterThan(15);
      for (let row = 0; row < chunk.rows; row++)
        for (const c of cellsOn(chunk, row))
          if (c.ch !== "\t") expect([row, c.col, drawnAt(lines[row] ?? "", c.col, c.ch)]).toEqual([row, c.col, c.ch]);
    });

  test("links: the label and the shown target are one link, in tables, lists and quotes too", async () => {
    const { chunk } = await both(SRC, 40);
    expect(chunk.links.map((l) => [chunk.runs[l.run]?.text.slice(l.start, l.end), l.href])).toEqual([
      ["toc (#x)", "#x"],
      ["the guide (guide.md)", "guide.md"],
      ["https://example.com/abc", "https://example.com/abc"],
      ["https://foo.bar", "https://foo.bar"],
      ["ref (http://ref)", "http://ref"],
      ["x (#y)", "#y"],
      ["l (z)", "z"],
      ["q (u)", "u"],
    ]);
  });

  test("a stretch across a wrap is drawn as one piece per row", async () => {
    const { chunk } = await both("alpha beta gamma delta", 14);
    const run = chunk.runs[0];
    if (!run) throw new Error("no run");
    expect(pieces(run, 6, 16).map((p) => [p.row, p.col, p.text.trim()])).toEqual([
      [0, 7, "beta"],
      [1, 1, "gamma"],
    ]);
  });

  test("headings and raw HTML names", async () => {
    const { chunk } = await both(SRC, 40);
    expect(chunk.headings.map((h) => [h.slug, h.top])).toEqual([
      ["a-b-toc", true],
      ["in-a-quote", false],
      ["setext-title", true],
    ]);
    expect(chunk.ids.map((i) => i.id)).toEqual(["spot"]);
  });

  test("heading names follow GitHub", () => {
    expect(slugOf("## Hello, World!")).toBe("hello-world");
    expect(slugOf("## `foo_bar` & baz")).toBe("foo_bar--baz");
    expect(slugOf("### 1. Über [link](x.md) ###")).toBe("1-über-link");
    expect(slugOf("## _it_ snake_case")).toBe("it-snake_case");
  });
});
