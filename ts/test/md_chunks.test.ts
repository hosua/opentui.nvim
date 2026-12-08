// The chunk splitter: where it may cut a document, and that every cut is one the parser cannot see.
import { describe, expect, test } from "bun:test";
import { splitMarkdown } from "../src/lib/md_chunks.ts";

const cut = (src: string) => splitMarkdown(src, { lines: 1, chars: 1 }).map((c) => c.src);
const plain = (src: string, o?: Parameters<typeof splitMarkdown>[1]) => splitMarkdown(src, o).map((c) => c.src);

describe("splitMarkdown", () => {
  test("a short document is one chunk", () => {
    expect(plain("# T\n\ntext\n")).toEqual(["# T\n\ntext\n"]);
    expect(plain("")).toEqual([""]);
    expect(plain("\n\n")).toEqual(["\n\n"]);
  });

  test("leading blank lines are dropped and every other line is kept, in order", () => {
    const src = "\n\n# T\n\none\n\n\ntwo\n\n- a\n- b\n\nthree";
    const parts = cut(src);
    expect(parts.length).toBeGreaterThan(1);
    expect(parts.join("\n").trim()).toBe(src.trim());
    expect(parts[0]?.startsWith("# T")).toBe(true);
  });

  test("it cuts between top-level blocks, not inside a fenced code block with blank lines", () => {
    const src = ["intro", "", "```ts", "a();", "", "b();", "", "text at column 0", "```", "", "after"].join("\n");
    const parts = cut(src);
    expect(parts.length).toBe(3);
    expect(parts[1]).toContain("b();");
    expect(parts[1]).toContain("```\n");
    expect(parts[2]).toBe("after");
  });

  test("a tilde fence is closed only by a tilde fence at least as long; an unclosed fence runs to the end", () => {
    expect(cut(["~~~~", "x", "", "~~~", "", "still code", "~~~~", "", "out"].join("\n")).length).toBe(2);
    expect(cut(["```", "x", "", "y", "", "z"].join("\n")).length).toBe(1);
  });

  test("raw HTML that runs past blank lines is not cut", () => {
    expect(cut(["<!--", "one", "", "two", "-->", "", "after"].join("\n")).length).toBe(2);
    expect(cut(["<pre>", "a", "", "b", "</pre>", "", "after"].join("\n")).length).toBe(2);
    expect(cut(["<script>", "a", "", "b", "</script>", "", "after"].join("\n")).length).toBe(2);
  });

  test("a list stays one list across blank lines, and an indented line never starts a chunk", () => {
    expect(cut(["- a", "", "- b", "", "1. c"].join("\n")).length).toBe(1);
    expect(cut(["- a", "", "  more of a", "", "para"].join("\n")).length).toBe(2);
    expect(cut(["text", "", "    indented code", "", "next"].join("\n")).length).toBe(2);
  });

  test("a bullet list with no blank line is cut between items and the pieces are tight; a loose or ordered one is not", () => {
    const items = Array.from({ length: 10 }, (_, i) => `- item ${i}`);
    const parts = splitMarkdown(["intro", "", ...items, "", "outro"].join("\n"), { lines: 3, chars: 1e9 });
    expect(parts.length).toBeGreaterThan(3);
    expect(parts.map((p) => p.tight)).toEqual(parts.map((_, i) => i > 0 && i < parts.length - 1));
    expect(
      parts
        .map((p) => p.src)
        .join("\n")
        .replace(/\n+/g, "\n"),
    ).toBe(["intro", ...items, "outro"].join("\n"));
    expect(cut(items.join("\n\n")).length).toBe(1);
    expect(cut(items.map((_, i) => `${i + 1}. x`).join("\n")).length).toBe(1);
    expect(cut(["- a", "* b", "* c"].join("\n")).length).toBe(2);
    expect(cut(["- a", "- b", "  ```", "  x", "", "  y", "  ```", "- c"].join("\n")).length).toBe(1);
    expect(cut(["- - -", "- - -"].join("\n")).length).toBe(1);
  });

  test("a link definition stays with the block before it and goes where it is used", () => {
    const src = [
      "# T",
      "",
      "See [the docs][d] and [x].",
      "",
      "[d]: https://example.com",
      "[x]: https://x.test",
      "",
      "intro",
      "",
      "more [again][D]",
    ].join("\n");
    const parts = cut(src);
    // no chunk is only definitions
    for (const p of parts) expect(p.split("\n").some((l) => l && !l.startsWith("["))).toBe(true);
    const use = parts.filter((p) => p.includes("[again][D]"))[0] as string;
    expect(use).toContain("[d]: https://example.com");
    expect(use).not.toContain("[x]: https://x.test");
    const first = parts.filter((p) => p.includes("See [the docs]"))[0] as string;
    expect(first).toContain("[d]: https://example.com");
    expect(first).toContain("[x]: https://x.test");
    expect(parts.filter((p) => p.includes("[d]: https://example.com")).length).toBe(2);
  });

  test("CRLF lines are cut like LF lines", () => {
    const parts = cut("a\r\n\r\nb\r\n\r\n```\r\nx\r\n\r\ny\r\n```\r\n\r\nc");
    expect(parts.length).toBe(4);
    expect(parts[2]).toContain("y");
  });

  test("a chunk is cut once it holds enough lines, never before", () => {
    const src = Array.from({ length: 100 }, (_, i) => `p${i}`).join("\n\n");
    const parts = plain(src, { lines: 40, chars: 1e9 });
    expect(parts.length).toBeGreaterThan(2);
    for (const p of parts.slice(0, -1)) expect(p.split("\n").length).toBeGreaterThanOrEqual(40);
    for (const p of parts) expect(p.split("\n").length).toBeLessThan(44);
  });
});
