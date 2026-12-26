// The reader without a renderer: a chunk's text is its source, one run per line.
import { describe, expect, test } from "bun:test";
import { type Measure, Reader } from "../src/lib/md_reader.ts";
import { type ChunkText, linksOf, slugOf } from "../src/lib/md_text.ts";

const measure: Measure = (src) => {
  const lines = src.split("\n");
  const t: ChunkText = { rows: lines.length, runs: [], links: [], headings: [], ids: [] };
  lines.forEach((text, row) => {
    if (text === "") return;
    const run = t.runs.length;
    t.runs.push({ text, row, cols: [1], starts: [0] });
    for (const m of text.matchAll(/<(\S+?)>/g)) t.links.push({ run, start: m.index, end: m.index + m[0].length, href: m[1] as string });
    if (text.startsWith("#")) t.headings.push({ row, slug: slugOf(text), top: true });
  });
  return t;
};
const settle = (r: Reader) => {
  for (let i = 0; r.busy && i < 1e6; i++) r.work(50);
  return r;
};
const open = (text: string, height = 10, start?: ConstructorParameters<typeof Reader>[2]) => {
  const r = new Reader(text, measure, start);
  r.resize(height);
  return settle(r);
};
const keys = (r: Reader, ...ks: string[]) => {
  for (const k of ks) r.key(k);
  return settle(r);
};
const line = (r: Reader) =>
  r.page
    .cells(r.row)
    .map((c) => c.ch)
    .join("");
const para = (n: number, f = (i: number) => `line ${i}`) => Array.from({ length: n }, (_, i) => `${f(i)}\n`).join("\n");

describe("search", () => {
  const doc = para(200, (i) => (i % 50 === 10 ? `foo bar ${i}` : i === 100 ? "food" : `text ${i}`));

  test("every key jumps to the closest match and counts anew; Esc goes back, Enter stays", () => {
    const r = open(doc);
    keys(r, "9", "0", "j");
    const from = r.row;
    keys(r, "/", "f");
    expect(line(r)).toBe("foo bar 60");
    keys(r, "o", "o");
    expect(r.search()).toMatchObject({ query: "foo", typing: true, at: 2, total: 5, complete: true });
    keys(r, "d");
    expect([line(r), r.search()?.at, r.search()?.total]).toEqual(["food", 1, 1]);
    keys(r, "x");
    expect([r.row, r.search()?.total]).toEqual([from, 0]);
    keys(r, "backspace", "escape");
    expect([r.row, r.search()]).toEqual([from, undefined]);
    keys(r, "/", "f", "o", "o", "return");
    expect([line(r), r.search()?.typing]).toEqual(["foo bar 60", false]);
  });

  test("n and N go round, with a count too", () => {
    const r = keys(open(doc), "/", "f", "o", "o", "return");
    expect(line(r)).toBe("foo bar 10");
    expect(line(keys(r, "n"))).toBe("foo bar 60");
    expect(line(keys(r, "2", "n"))).toBe("foo bar 110");
    expect(line(keys(r, "n", "n"))).toBe("foo bar 10");
    expect(line(keys(r, "N"))).toBe("foo bar 160");
    expect(r.search()).toMatchObject({ at: 5, total: 5 });
  });

  test("smart case, and characters a pattern would read are plain text", () => {
    const r = open("Alpha a.b\n\nalpha axb");
    expect(keys(r, "/", "a", "l").search()?.total).toBe(2);
    keys(r, "escape", "/", "A", "l");
    expect(r.search()?.total).toBe(1);
    keys(r, "escape", "/", "a", ".", "b");
    expect(r.search()?.total).toBe(1);
  });

  test("a cancelled prompt leaves the search before it", () => {
    const r = keys(open(doc), "/", "f", "o", "o", "return", "/", "t", "e", "escape");
    expect(r.search()).toMatchObject({ query: "foo", total: 5 });
  });

  test("Tab goes to matches while there is a search, to links again after Esc", () => {
    const r = keys(open("<a.md>\n\nfoo\n\n<b.md>\n\nfoo"), "/", "f", "o", "o", "return");
    expect(r.row).toBe(2);
    expect(keys(r, "tab").row).toBe(6);
    expect(keys(r, "S-tab").row).toBe(2);
    expect(r.key("escape")).toBeNull();
    keys(r, "tab");
    expect(r.link()?.href).toBe("b.md");
    expect(r.key("escape")).toEqual({ quit: true });
  });

  test("typing never waits for the count: a slice ends on time and the rest follows", () => {
    const r = new Reader(
      para(20000, (i) => `foo ${i}`),
      measure,
    );
    r.resize(20);
    r.work(1);
    r.key("/");
    r.key("f");
    r.key("o");
    expect(r.search()).toMatchObject({ query: "fo", complete: false });
    expect(line(r)).toBe("foo 0");
    const t = performance.now();
    r.work(5);
    expect(performance.now() - t).toBeLessThan(60);
    settle(r);
    expect(r.search()).toMatchObject({ at: 1, total: 20000, complete: true });
  });

  test("n past the part searched so far arrives when the search gets there", () => {
    const r = new Reader(
      para(20000, (i) => (i === 0 || i === 19000 ? "foo" : "x")),
      measure,
    );
    r.resize(20);
    r.work(1);
    for (const k of ["/", "f", "o", "o", "return", "n"]) r.key(k);
    expect(r.looking).toBe(true);
    settle(r);
    expect([line(r), r.row > 30000, r.looking]).toEqual(["foo", true, false]);
  });
});

describe("links", () => {
  const doc = `${para(20)}\n<one.md> and <two.md>\n\n${para(20)}\n<#the-end>\n\n${para(30)}\n## The end!\n\nlast\n\n${para(20)}`;
  test("the legend names the reader's own keys, not the Vim motions", () => {
    const r = open("<b.md>\n");
    expect(r.legend().map((i) => `${i.key} ${i.desc}`)).toEqual(["/ search", "Tab/Shift+Tab link", "q/Esc quit"]);
  });

  test("Tab: the closest first, then the next; S-Tab: the one before; both go round", () => {
    const r = keys(open(doc), "G", "tab");
    expect(r.link()?.href).toBe("#the-end");
    expect(keys(r, "S-tab").link()?.href).toBe("two.md");
    expect(keys(r, "S-tab").link()?.href).toBe("one.md");
    expect(keys(r, "S-tab").link()?.href).toBe("#the-end");
    expect(keys(r, "tab").link()?.href).toBe("one.md");
    expect(r.key("return")).toMatchObject({ link: { href: "one.md" } });
  });
  test("Enter off a link does nothing", () => {
    expect(open(doc).key("return")).toBeNull();
  });
  test("a heading link puts the heading at the top, C-o comes back", () => {
    const r = keys(open(doc), "G", "tab");
    const from = [r.row, r.top];
    r.toAnchor("#the-end");
    expect([line(r), r.row - r.top]).toEqual(["## The end!", 0]);
    keys(r, "C-o");
    expect([r.row, r.top]).toEqual(from as number[]);
  });
  test("a heading that is not there says so", () => {
    const r = open(doc);
    r.toAnchor("#nope");
    expect(r.note).toBe("No heading for #nope");
  });
  test("repeated headings are numbered; names are decoded", () => {
    const r = open("# A\n\n# A\n\n# Über uns\n\n# A");
    r.toAnchor("#a-2");
    expect(r.row).toBe(6);
    r.toAnchor("#%C3%BCber-uns");
    expect(r.row).toBe(4);
  });
  test("a label and its shown target are one link", () => {
    const l = (text: string, url?: string) => ({ text, code: false, ...(url ? { link: { url } } : {}) });
    expect(linksOf([l("see "), l("x", "u"), l(" "), l("(", "u"), l("u", "u"), l(")", "u"), l(" "), l("y", "u")]).links).toEqual([
      { start: 4, end: 9, href: "u" },
      { start: 10, end: 11, href: "u" },
    ]);
  });
});

describe("the cursor", () => {
  test("words, line ends and columns", () => {
    const r = open("ab cd, ef\n\nxy");
    const at = (...k: string[]) => [keys(r, ...k).row, r.col];
    expect(at("w")).toEqual([0, 4]);
    expect(at("w")).toEqual([0, 6]);
    expect(at("e")).toEqual([0, 9]);
    expect(at("w")).toEqual([2, 1]);
    expect(at("b")).toEqual([0, 8]);
    expect(at("0")).toEqual([0, 1]);
    expect(at("$")).toEqual([0, 9]);
    expect(at("j", "j")).toEqual([2, 2]);
    expect(at("k", "k")).toEqual([0, 9]);
  });
  test("scrolling takes the cursor along; the ends of the page can be reached", () => {
    const r = open(para(100));
    r.scroll(30);
    expect(r.row).toBe(33);
    r.scroll(-1000);
    expect([r.top, r.row]).toEqual([0, 6]);
    expect(keys(r, "G").row).toBe(r.page.total - 1);
    expect(keys(r, "g", "g").row).toBe(0);
    expect(keys(r, "1", "5", "G").row).toBe(14);
    keys(r, "C-d", "C-d");
    expect([r.top, r.row]).toEqual([18, 24]);
  });
  test("a place brings the reader back to the same character and view, also after the text changed", () => {
    const r = keys(open(para(300)), "4", "0", "0", "j", "l", "l");
    const place = r.place();
    const again = open(para(300), 10, { place });
    expect([again.row, again.col, again.top]).toEqual([r.row, r.col, r.top]);
    again.load(`${para(300)}\nmore`);
    settle(again);
    expect(again.row).toBe(r.row);
  });
  test("an edit above does not move what is read; a changed heading falls back to the place", () => {
    const doc = (above: number) => `${para(above, (i) => `above ${i}`)}\n# A\n\n${para(40)}`;
    const r = keys(open(doc(3)), "3", "0", "j");
    const [was, off] = [line(r), r.row - r.top];
    r.load(doc(50));
    settle(r);
    expect([line(r), r.row - r.top]).toEqual([was, off]);
    r.load(doc(50).replace("# A", "# B"));
    settle(r);
    expect(line(r)).toBe(was);
  });
  test("another page opens at an anchor, and C-o there has nothing to undo", () => {
    const r = open("# A");
    r.load(`${para(50)}\n## Far\n\n${para(50)}`, { anchor: "far" });
    settle(r);
    expect([line(r), r.canBack]).toEqual(["## Far", false]);
    expect(r.key("C-o")).toEqual({ back: true });
  });
  test("an empty page takes keys", () => {
    const r = keys(open("", 10, { heading: 0 }), "j", "G", "tab", "/", "a", "return", "n", "w");
    expect([r.row, r.busy]).toEqual([0, false]);
  });
  test("opens on a heading", () => {
    const r = open(`# A\n\n${para(50)}\n# B\n\n${para(50)}`, 10, { heading: 1 });
    expect([line(r), r.row - r.top]).toEqual(["# B", 0]);
  });
});
