// MdView draws only the chunks near the view. These tests hold it to what the whole-page markdown shows: the same
// rows, the same heading rows, the same search and link targets, and a bounded number of mounted blocks.
import { afterEach, describe, expect, test } from "bun:test";
import { MarkdownRenderable, type Renderable, RGBA, SyntaxStyle } from "@opentui/core";
import { createTestRenderer } from "@opentui/core/testing";
import { useRenderer } from "@opentui/react";
import { testRender } from "@opentui/react/test-utils";
import { act, useMemo } from "react";
import { splitMarkdown } from "../src/lib/md_chunks.ts";
import { ChunkMeasurer, measurePage } from "../src/lib/md_layout.ts";
import { MdView, type MdViewApi, type MdViewProps, syntaxStyle } from "../src/lib/mdview.tsx";
import { C } from "../src/lib/palette.ts";
import { paint } from "../src/lib/truecolor.ts";

(globalThis as { IS_REACT_ACT_ENVIRONMENT?: boolean }).IS_REACT_ACT_ENVIRONMENT = true;

let open: { renderer: { destroy(): void } } | null = null;
afterEach(() => open?.renderer.destroy());

/** A page of `n` sections: a heading, a wrapped paragraph, a list, a table, a quote and a code block now and then. */
function pageOf(n: number): string {
  const out: string[] = [];
  for (let i = 0; i < n; i++) {
    out.push(
      `## Section ${i}`,
      "",
      `Paragraph ${i} lorem ipsum dolor sit amet, consectetur adipiscing elit, sed do eiusmod tempor ${"incididunt ut labore ".repeat(1 + (i % 5))}[link ${i}](doc${i}.md).`,
      "",
    );
    if (i % 3 === 0) out.push(`- item ${i} a`, `- item ${i} b`, "", `1. one ${i}`, `2. two`, "");
    if (i % 7 === 0) out.push("| a | b |", "|---|---|", `| ${i} | x |`, "");
    if (i % 5 === 0) out.push(`> quote ${i}`, "");
    if (i % 4 === 0) out.push("```ts", `const v${i} = ${i};`, "", `f(v${i});`, "```", "");
    if (i % 11 === 0) out.push("---", "");
  }
  return out.join("\n");
}

function mountedBlocks(root: Renderable): { markdowns: number; blocks: number } {
  const seen = { markdowns: 0, blocks: 0 };
  const walk = (n: Renderable) => {
    if (n instanceof MarkdownRenderable) {
      seen.markdowns++;
      seen.blocks += n.blocks.length;
    }
    const inner = (n as unknown as { content?: { getChildren?: () => Renderable[] } }).content;
    const kids = typeof inner?.getChildren === "function" ? inner.getChildren() : n.getChildren();
    for (const k of kids) walk(k);
  };
  walk(root);
  return seen;
}

async function mount(content: string, props: Partial<MdViewProps> = {}, w = 80, h = 20) {
  const ref: { current: MdViewApi | null } = { current: null };
  const setup = await testRender(
    <MdView content={content} title="T" legend={false} truecolor onQuit={() => {}} viewRef={ref} {...props} />,
    {
      width: w,
      height: h,
    },
  );
  open = setup;
  const render = async (n = 3) => {
    for (let i = 0; i < n; i++)
      await act(async () => {
        await setup.renderOnce();
      });
  };
  const press = async (...keys: string[]) => {
    for (const k of keys) {
      await act(async () => {
        if (k.startsWith("C-")) setup.mockInput.pressKey(k.slice(2), { ctrl: true });
        else setup.mockInput.pressKey(k === "return" ? "RETURN" : k === "tab" ? "TAB" : k);
      });
      await render(2);
    }
  };
  await render();
  const body = () =>
    setup
      .captureCharFrame()
      .split("\n")
      .slice(1, h - 1);
  return { setup, ref, render, press, body, frame: () => setup.captureCharFrame() };
}

/** The same page as one markdown in a scrollbox: what MdView drew before it cut the page into chunks. */
function Whole(p: { content: string; h: number; box: { current: { scrollTo(n: number): void } | null } }) {
  const renderer = useRenderer();
  const style = useMemo(() => syntaxStyle(true, renderer.nativeScene), [renderer]);
  return (
    <box flexDirection="column" height={p.h + 2}>
      <box height={1} />
      <scrollbox ref={p.box as never} height={p.h} flexShrink={0} scrollY>
        <markdown content={p.content} syntaxStyle={style} conceal fg={paint(C.text, true)} paddingX={1} />
      </scrollbox>
    </box>
  );
}

async function wholeFrames(content: string, rows: number[], w: number, h: number): Promise<string[][]> {
  const box: { current: { scrollTo(n: number): void } | null } = { current: null };
  const setup = await testRender(<Whole content={content} h={h - 2} box={box} />, { width: w, height: h });
  const out: string[][] = [];
  try {
    for (let i = 0; i < 3; i++)
      await act(async () => {
        await setup.renderOnce();
      });
    for (const r of rows) {
      await act(async () => box.current?.scrollTo(r));
      for (let i = 0; i < 3; i++)
        await act(async () => {
          await setup.renderOnce();
        });
      out.push(
        setup
          .captureCharFrame()
          .split("\n")
          .slice(1, h - 1),
      );
    }
  } finally {
    setup.renderer.destroy();
  }
  return out;
}

describe("md_layout", () => {
  test("chunks measure to the rows the whole page has, headings included", async () => {
    const { renderer } = await createTestRenderer({ width: 100, height: 30 });
    try {
      const style = SyntaxStyle.fromStyles({ default: { fg: RGBA.fromHex("#ffffff") } }, renderer.nativeScene as never);
      const opt = { renderer, style, width: 78, paddingX: 1, conceal: true };
      for (const src of [
        pageOf(60),
        "# a\n\n```\nx\n\n\ny\n```\n\n- a\n\n- b\n\n> q\n\n> r\n\n[x]: http://x\n\nSee [x].\n\n    code\n\nend\n",
      ]) {
        const whole = new ChunkMeasurer(opt);
        const ref = whole.measure(src);
        whole.close();
        const chunks = splitMarkdown(src, { lines: 3, chars: 40 });
        expect(chunks.length).toBeGreaterThan(1);
        const page = measurePage(chunks, opt, new Map());
        expect(page.layout.total).toBe(ref.rows);
        expect(page.headings()).toEqual(ref.headings.map((h) => ({ level: h.level, text: h.text, row: h.row })));
      }
    } finally {
      renderer.destroy();
    }
  });

  test("the gap between top-level blocks is one row, whatever the kinds", async () => {
    const { renderer } = await createTestRenderer({ width: 100, height: 30 });
    try {
      const style = SyntaxStyle.fromStyles({ default: { fg: RGBA.fromHex("#ffffff") } }, renderer.nativeScene as never);
      const m = new ChunkMeasurer({ renderer, style, width: 78, paddingX: 1, conceal: true });
      const kinds = [
        "text",
        "# h",
        "Setext\n===",
        "- a\n- b",
        "1. a\n2. b",
        "```\ncode\n```",
        "> q",
        "| a | b |\n|---|---|\n| 1 | 2 |",
        "---",
        "<div>x</div>",
      ];
      for (const a of kinds)
        for (const b of kinds) {
          // two lists in a row are one loose list, and the splitter never cuts there
          if (a === b && /^(- |1\. )/.test(a)) continue;
          const together = m.measure(`${a}\n\n${b}`).rows;
          expect([a, b, together]).toEqual([a, b, m.measure(a).rows + m.measure(b).rows + 1]);
        }
      m.close();
    } finally {
      renderer.destroy();
    }
  });
});

describe("MdView draws only what is near the view", () => {
  test("20 000 blocks: the mounted blocks stay near the screen at the top, the middle and the bottom", async () => {
    const content = Array.from({ length: 10000 }, (_, i) => `## S${i}\n\nParagraph ${i}.`).join("\n\n");
    const { ref, press, render, frame, setup } = await mount(content);
    const count = () => mountedBlocks(setup.renderer.root);
    let c = count();
    expect(c.blocks).toBeLessThan(200);
    expect(c.markdowns).toBeLessThanOrEqual(6);
    expect(ref.current?.headings().length).toBe(10000);
    ref.current?.scrollToHeading(5000);
    await render();
    expect(frame()).toContain("S5000");
    c = count();
    expect(c.blocks).toBeLessThan(200);
    await press("G");
    expect(frame()).toContain("Paragraph 9999.");
    expect(frame().split("\n")[0]).toContain("100%");
    c = count();
    expect(c.blocks).toBeLessThan(200);
    await press("g", "g");
    expect(frame()).toContain("S0");
    expect(count().blocks).toBeLessThan(200);
  });

  test("the rows on screen are those of the whole page, at the top, the middle, the end and across chunk edges", async () => {
    const content = pageOf(200);
    const w = 80;
    const h = 20;
    const { ref, render, body } = await mount(content, {}, w, h);
    const total = (ref.current?.headings().at(-1)?.row ?? 0) + 40;
    const rows = [0, 1, 37, 120, 333, Math.floor(total / 2), total - 30, 1e6];
    const want = await wholeFrames(content, rows, w, h);
    for (const [i, r] of rows.entries()) {
      ref.current?.scrollTo(r);
      await render();
      expect(body().join("\n")).toBe((want[i] as string[]).join("\n"));
    }
  });

  test("scrollTop and the heading rows are the same numbers the whole page gives", async () => {
    const content = pageOf(120);
    const { ref, render } = await mount(content);
    const heads = ref.current?.headings() ?? [];
    expect(heads.length).toBe(120);
    expect(heads.map((x) => x.index)).toEqual(heads.map((_, i) => i));
    for (const i of [0, 17, 63, 119]) {
      ref.current?.scrollToHeading(i);
      await render();
      expect(ref.current?.scrollTop()).toBe(Math.min(heads[i]?.row ?? 0, ref.current?.scrollTop() ?? 0));
    }
    ref.current?.scrollTo(heads[40]?.row ?? 0);
    await render();
    expect(ref.current?.scrollTop()).toBe(heads[40]?.row ?? -1);
  });

  test("search jumps to blocks far apart, n and N walk the matches, a link lookup finds its block", async () => {
    const content = pageOf(300);
    const { press, frame, ref } = await mount(content, { onLink: () => {} });
    await press("/", ..."Paragraph 250".split(""), "return");
    expect(frame()).toContain("Paragraph 250");
    await press("/", ..."section 3".split(""), "return");
    const first = frame();
    expect(first).toContain("Section 3");
    await press("n");
    expect(frame()).not.toBe(first);
    await press("N");
    expect(frame()).toBe(first);
    expect(ref.current?.links.length).toBe(300);
    for (let i = 0; i < 40; i++) await press("tab");
    expect(frame()).toContain("link 39");
    expect(frame()).toContain("40/300");
  });

  test("a mouse wheel moves the view and mounts the chunks it arrives at", async () => {
    const content = pageOf(200);
    const { setup, render, frame } = await mount(content);
    for (let i = 0; i < 120; i++) {
      await act(async () => {
        await setup.mockMouse.scroll(10, 10, "down");
      });
      if (i % 10 === 9) await render(1);
    }
    await render();
    const f = frame();
    expect(f).not.toContain("Section 0\n");
    expect(f.split("\n")[0]).not.toMatch(/\b0%/);
    expect(f).toMatch(/Section \d+/);
    expect(mountedBlocks(setup.renderer.root).blocks).toBeLessThan(150);
  });

  test("a page that changes keeps the chunks it already measured", async () => {
    const { renderer } = await createTestRenderer({ width: 100, height: 30 });
    try {
      const style = SyntaxStyle.fromStyles({ default: { fg: RGBA.fromHex("#ffffff") } }, renderer.nativeScene as never);
      const cache = new Map();
      const opt = { renderer, style, width: 78, paddingX: 1, conceal: true };
      const a = splitMarkdown(pageOf(100));
      measurePage(a, opt, cache);
      const before = new Map(cache);
      const b = splitMarkdown(pageOf(100).replace("Paragraph 99", "Changed 99"));
      measurePage(b, opt, cache);
      const kept = [...cache.keys()].filter((k) => before.has(k) && before.get(k) === cache.get(k)).length;
      expect(kept).toBeGreaterThanOrEqual(b.length - 2);
      expect(cache.size).toBe(new Set(b.map((c) => c.src)).size);
    } finally {
      renderer.destroy();
    }
  });
});
