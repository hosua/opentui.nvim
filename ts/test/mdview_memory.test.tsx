// What MdView does about the garbage it makes: measuring a page leaves renderables and strings behind, and so does
// every chunk that scrolls out of the mounted window. The collector runs late, so the viewer collects on its own cues
// (docs/memory.md has the numbers). Counted through Bun.gc, which is deterministic where RSS is not.
import { afterEach, describe, expect, spyOn, test } from "bun:test";
import { RGBA, SyntaxStyle } from "@opentui/core";
import { createTestRenderer } from "@opentui/core/testing";
import { testRender } from "@opentui/react/test-utils";
import { act } from "react";
import { splitMarkdown } from "../src/lib/md_chunks.ts";
import { measurePage } from "../src/lib/md_layout.ts";
import { MdView } from "../src/lib/mdview.tsx";

(globalThis as { IS_REACT_ACT_ENVIRONMENT?: boolean }).IS_REACT_ACT_ENVIRONMENT = true;

let open: { renderer: { destroy(): void } } | null = null;
afterEach(() => open?.renderer.destroy());

/** About `kb` KB of paragraphs, a list and a table per section. */
function pageOf(kb: number): string {
  const out: string[] = [];
  for (let i = 0; out.join("\n").length < kb * 1024; i++)
    out.push(
      `## Section ${i}`,
      "",
      `Paragraph ${i}: lorem ipsum dolor sit amet, consectetur adipiscing elit, sed do eiusmod tempor incididunt ut labore.`,
      "",
      `- item ${i} a`,
      `- item ${i} b`,
      "",
      "| a | b |",
      "|---|---|",
      `| ${i} | x |`,
      "",
    );
  return out.join("\n");
}

const sleep = (ms: number) => new Promise((r) => setTimeout(r, ms));

describe("collecting while a page is measured", () => {
  test("a big page is collected every few KB of source, and once more when the measurer is gone", async () => {
    const { renderer } = await createTestRenderer({ width: 100, height: 30 });
    const gc = spyOn(Bun, "gc");
    try {
      const style = SyntaxStyle.fromStyles({ default: { fg: RGBA.fromHex("#ffffff") } }, renderer.nativeScene as never);
      const src = pageOf(120);
      const chunks = splitMarkdown(src);
      const opt = { renderer, style, width: 78, paddingX: 1, conceal: true };
      const cache = new Map();
      gc.mockClear();
      measurePage(chunks, opt, cache);
      // 120 KB of source: one collection per 8 KB while measuring, plus the last one
      expect(gc.mock.calls.length).toBeGreaterThanOrEqual(Math.floor(src.length / 8192));
      // measured again from the cache: nothing was made, nothing to collect
      gc.mockClear();
      measurePage(chunks, opt, cache);
      expect(gc.mock.calls.length).toBe(0);
    } finally {
      gc.mockRestore();
      renderer.destroy();
    }
  });
});

describe("collecting while a page is viewed", () => {
  test("a burst of keys is collected once, after it ends; an idle page is not collected again", async () => {
    const setup = await testRender(<MdView content={pageOf(60)} title="T" legend={false} truecolor onQuit={() => {}} />, {
      width: 80,
      height: 20,
    });
    open = setup;
    const render = async (n = 3) => {
      for (let i = 0; i < n; i++)
        await act(async () => {
          await setup.renderOnce();
        });
    };
    await render();
    await sleep(400);
    const gc = spyOn(Bun, "gc");
    try {
      for (let i = 0; i < 6; i++) {
        await act(async () => setup.mockInput.pressKey("d", { ctrl: true }));
        await render(2);
      }
      // still inside the burst: the timer is re-armed by each change, so nothing was collected yet
      expect(gc.mock.calls.length).toBe(0);
      await sleep(400);
      expect(gc.mock.calls.length).toBe(1);
      await sleep(400);
      expect(gc.mock.calls.length).toBe(1);
    } finally {
      gc.mockRestore();
    }
  });
});
