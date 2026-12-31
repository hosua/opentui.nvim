// MdReader as drawn: the cursor, the focused link, the search prompt and the page under them.
import { afterEach, expect, test } from "bun:test";
import { testRender } from "@opentui/react/test-utils";
import { act } from "react";
import { MdReader, type MdReaderProps } from "../src/lib/mdreader.tsx";
import { DEFAULT_TOKENS as K } from "../src/lib/theme.ts";

(globalThis as { IS_REACT_ACT_ENVIRONMENT?: boolean }).IS_REACT_ACT_ENVIRONMENT = true;

const PAGE = `# Title\n\n- [Setup](#setup)\n- [Other](other.md)\n\n${"Some *needle* text.\n\n".repeat(20)}## Setup\n\nHow to [install](https://example.com).\n\n${"End.\n\n".repeat(20)}`;
let open: { renderer: { destroy(): void } } | null = null;
const close = () => act(async () => open?.renderer.destroy());
afterEach(async () => {
  await close();
});

async function mount(props: Partial<MdReaderProps> = {}, w = 60, h = 14) {
  const calls: unknown[] = [];
  const setup = await testRender(
    <MdReader content={PAGE} id="a" size={{ w, h }} onQuit={() => calls.push("quit")} onLink={(l) => calls.push(l.href)} {...props} />,
    { width: w, height: h },
  );
  open = setup;
  const idle = async (n = 5) => {
    for (let i = 0; i < n; i++)
      await act(async () => {
        await Bun.sleep(4);
        await setup.renderOnce();
      });
  };
  const press = async (...keys: string[]) => {
    for (const k of keys) {
      await act(async () => {
        const named: Record<string, string> = { return: "RETURN", escape: "ESCAPE", tab: "TAB", backspace: "BACKSPACE" };
        if (k.startsWith("C-")) setup.mockInput.pressKey(k.slice(2), { ctrl: true });
        else setup.mockInput.pressKey((named[k] ?? k) as never);
        if (k === "escape") await Bun.sleep(60);
      });
      await idle(1);
    }
    await idle(2);
  };
  await idle(8);
  const frame = () => setup.captureCharFrame().split("\n");
  /** The text drawn on background `hex`. */
  const on = (hex: string) =>
    setup
      .captureSpans()
      .lines.flatMap((l) => l.spans)
      .filter((s) => {
        const c = [s.bg.r, s.bg.g, s.bg.b].map((v) =>
          Math.round(v * 255)
            .toString(16)
            .padStart(2, "0"),
        );
        return s.bg.a > 0 && `#${c.join("")}` === hex.toLowerCase();
      })
      .map((s) => s.text);
  return { calls, press, idle, frame, on, setup };
}

test("a cursor, no way to edit, q quits", async () => {
  const t = await mount();
  expect(t.on(K.fg)).toEqual(["T"]);
  const before = t.frame().slice(0, 13);
  await t.press("x", "i", "a", "d", "p");
  expect(t.frame().slice(0, 13)).toEqual(before);
  await t.press("l");
  expect(t.on(K.fg)).toEqual(["i"]);
  await t.press("q");
  expect(t.calls).toEqual(["quit"]);
});

test("Tab highlights the link, Enter follows it: a heading here, anything else through onLink", async () => {
  const t = await mount();
  await t.press("tab");
  expect(t.on(K.info).join("")).toBe("etup (#setup)");
  expect(t.frame()[13]).toContain("1/3  → #setup");
  await t.press("return");
  expect(t.frame()[0]).toContain("Setup");
  expect(t.calls).toEqual([]);
  await t.press("C-o", "tab", "return");
  expect(t.calls).toEqual(["other.md"]);
});

test("linkTargets={false}: labels only, the marks sit on them and the status line says where they go", async () => {
  const content = "See [the setup](setup.md) or [more](other.md) or https://example.com.\n\n| a | b |\n|---|---|\n| [cell](c.md) | x |\n";
  const t = await mount({ content, linkTargets: false });
  const text = t.frame().join("\n");
  expect(text).toContain("See the setup or more or https://example.com.");
  expect(text).not.toContain("(setup.md)");
  expect(text).not.toContain("(c.md)");
  await t.press("tab");
  expect(t.on(K.info).join("")).toBe("he setup");
  expect(t.frame()[13]).toContain("1/4  → setup.md");
  await t.press("tab", "return");
  expect(t.calls).toEqual(["other.md"]);
  await t.press("tab", "tab");
  expect(t.on(K.info).join("")).toBe("ell");
});

test("the prompt sits at the bottom left on its own background, with a live counter", async () => {
  const t = await mount();
  await t.press("/", "n", "e", "e");
  expect(t.frame()[13]).toStartWith(" /nee█  1/20 ");
  expect(t.on(K.select_bg).join("")).toContain("/nee");
  expect(t.on(K.match)).toEqual(["ee"]);
  await t.press("return", "n");
  expect(t.frame()[13]).toStartWith(" /nee  2/20 ");
  await t.press("/", "z", "z");
  expect(t.frame()[13]).toContain("no matches");
  await t.press("escape", "escape");
  expect(t.frame()[13]).not.toContain("/");
});

test("the marks lie on the text they mark, scrolled and in tables", async () => {
  const table = `${"Row.\n\n".repeat(30)}| a | find me |\n|:-:|--:|\n| 日本 | find me too |\n\n\`\`\`js\n\tfind()\n\`\`\`\n`;
  const t = await mount({ content: table });
  const plain = async () => t.frame().slice(0, 13).join("\n");
  await t.press("G");
  const before = await plain();
  await t.press("/", "f", "i", "n", "d");
  expect(await plain()).toBe(before);
  expect(t.frame()[13]).toContain("/3");
});

test("an app's own key runs, and is a letter like any other in the prompt", async () => {
  let ran = 0;
  let legend = "";
  const t = await mount({
    keys: [{ key: "s", desc: "source", run: () => ran++ }],
    onLegend: (l) => (legend = l.map((i) => i.desc).join()),
  });
  expect(legend).toStartWith("source,");
  await t.press("s", "/", "s");
  expect(ran).toBe(1);
  expect(legend).not.toContain("source");
  expect(t.frame()[13]).toStartWith(" /s█");
});

test("opens at a place and reports where it is", async () => {
  let place: unknown;
  const t = await mount({ onMove: (p) => (place = p) });
  await t.press("2", "0", "j");
  const frame = t.frame();
  await close();
  const again = await mount({ start: { place: place as never } });
  expect(frame.join("")).toContain("needle");
  expect(again.frame()).toEqual(frame);
});
