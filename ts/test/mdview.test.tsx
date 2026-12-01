// The markdown viewer through OpenTUI's test renderer: layout, the legend, keys, search.
import { afterEach, describe, expect, test } from "bun:test";
import { readFileSync } from "node:fs";
import { join } from "node:path";
import type { KeyInput } from "@opentui/core/testing";
import { testRender } from "@opentui/react/test-utils";
import { act } from "react";
import { MdView } from "../src/cmd/mdview.tsx";

(globalThis as { IS_REACT_ACT_ENVIRONMENT?: boolean }).IS_REACT_ACT_ENVIRONMENT = true;

const doc = readFileSync(join(import.meta.dir, "fixtures/doc.md"), "utf8");
let open: { renderer: { destroy(): void } } | null = null;
afterEach(() => open?.renderer.destroy());

async function mount(w: number, h: number, props: { legend?: boolean; onQuit?: () => void } = {}) {
  const setup = await testRender(
    <MdView content={doc} title="Fixture" legend={props.legend ?? true} truecolor onQuit={props.onQuit ?? (() => {})} />,
    { width: w, height: h },
  );
  open = setup;
  const frame = async () => {
    await act(async () => {
      await setup.renderOnce();
    });
    return setup.captureCharFrame().replace(/\n$/, "");
  };
  const press = async (...keys: string[]) => {
    for (const k of keys) {
      await act(async () => {
        const named: Record<string, KeyInput> = { return: "RETURN", escape: "ESCAPE", backspace: "BACKSPACE" };
        if (k.startsWith("C-")) setup.mockInput.pressKey(k.slice(2), { ctrl: true });
        else setup.mockInput.pressKey(named[k] ?? k);
      });
      await act(async () => {
        await setup.renderOnce();
      });
      await act(async () => {
        await setup.renderOnce();
      });
    }
  };
  await frame();
  return { frame, press };
}

describe("md view", () => {
  test("renders header, concealed markup, highlighted code block text and the legend", async () => {
    const { frame } = await mount(100, 30);
    const f = await frame();
    const lines = f.split("\n");
    expect(lines[0]).toContain("Fixture");
    expect(lines[0]).toMatch(/0%|All/);
    expect(f).toContain("Fixture document");
    expect(f).not.toContain("# Fixture document");
    expect(f).toContain("export function add");
    expect(f).toContain("☐ todo");
    expect(f).toContain("/ n N");
    for (const l of lines) expect(Bun.stringWidth(l)).toBeLessThanOrEqual(100);
  });

  test("--no-legend hides the legend", async () => {
    const { frame } = await mount(100, 30, { legend: false });
    expect(await frame()).not.toContain("half page");
  });

  test("a terminal below the minimum size says so", async () => {
    const { frame } = await mount(20, 4);
    expect(await frame()).toContain("terminal too small");
  });

  test("G goes to the end, gg back, ^d scrolls", async () => {
    const { frame, press } = await mount(100, 30);
    await press("G");
    let f = await frame();
    expect(f).toContain("Paragraph 30");
    expect(f.split("\n")[0]).toContain("100%");
    await press("g", "g");
    f = await frame();
    expect(f).toContain("Fixture document");
    await press("C-d");
    f = await frame();
    expect(f).not.toContain("Fixture document");
  });

  test("/ search scrolls to the match and shows the pattern", async () => {
    const { frame, press } = await mount(100, 30);
    await press("/", ..."needle".split(""), "return");
    const f = await frame();
    expect(f).toContain("needle, consectetur");
    expect(f).toContain("/needle");
  });

  test("a miss is reported", async () => {
    const { frame, press } = await mount(100, 30);
    await press("/", "n", "o", "p", "e", "return");
    expect(await frame()).toContain("Pattern not found: nope");
  });

  test("q quits", async () => {
    let quit = 0;
    const { press } = await mount(100, 30, { onQuit: () => quit++ });
    await press("q");
    expect(quit).toBe(1);
  });
});
