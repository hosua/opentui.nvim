// Tester: search offsets and heading rows after a content change that keeps most blocks (markdown-tuiview's case).
import { afterEach, expect, test } from "bun:test";
import { testRender } from "@opentui/react/test-utils";
import { act, useState } from "react";
import { MdView, type MdViewApi } from "../src/lib/mdview.tsx";

(globalThis as { IS_REACT_ACT_ENVIRONMENT?: boolean }).IS_REACT_ACT_ENVIRONMENT = true;
let open: { renderer: { destroy(): void } } | null = null;
afterEach(() => open?.renderer.destroy());

const filler = (tag: string) => Array.from({ length: 20 }, (_, i) => `${tag} filler ${i + 1}.\n`);
const page = (tail: string) =>
  [
    "# Top",
    "",
    "intro text",
    "",
    "## Mid",
    "",
    ...filler("mid"),
    "## Deep",
    "",
    "keptneedle lives here.",
    "",
    ...filler("deep"),
    "## End",
    "",
    tail,
  ].join("\n");

function Swap(p: { set: (fn: (c: string) => void) => void; first: string; viewRef: { current: MdViewApi | null } }) {
  const [content, setContent] = useState(p.first);
  p.set(setContent);
  return <MdView content={content} title="T" legend={false} truecolor onQuit={() => {}} viewRef={p.viewRef} />;
}

async function run(first: string, next: string) {
  const ref: { current: MdViewApi | null } = { current: null };
  let set: (c: string) => void = () => {};
  const setup = await testRender(<Swap first={first} set={(f) => (set = f)} viewRef={ref} />, { width: 80, height: 14 });
  open = setup;
  const render = async (n = 3) => {
    for (let i = 0; i < n; i++)
      await act(async () => {
        await setup.renderOnce();
      });
  };
  await render();
  await act(async () => set(next));
  await render(4);
  const press = async (...keys: string[]) => {
    for (const k of keys) {
      await act(async () => {
        setup.mockInput.pressKey(k === "return" ? "RETURN" : k);
      });
      await render(1);
    }
    await render(2);
  };
  return { ref, press, frame: () => setup.captureCharFrame() };
}

test("search finds a kept block far down after only the tail changed, and scrolls to it", async () => {
  const { press, frame } = await run(page("tail one."), page("tail two."));
  await press("/", ..."keptneedle".split(""), "return");
  expect(frame()).toContain("keptneedle");
});

test("search finds text added in the changed block, and not text that was replaced", async () => {
  const { press, frame } = await run(page("oldtailword here."), page("newtailword here."));
  await press("/", ..."newtailword".split(""), "return");
  expect(frame()).toContain("newtailword");
});

test("a removed block's text is not found any more", async () => {
  const { press, frame } = await run(page("oldtailword here."), page("tail two."));
  await press("/", ..."oldtailword".split(""), "return");
  expect(frame()).toContain("Pattern not found: oldtailword");
});

test("heading rows after the change point at the kept and the changed headings", async () => {
  const { ref } = await run(page("tail one."), `${page("tail two.")}\n\n## Extra\n\nmore.\n`);
  const h = ref.current?.headings() ?? [];
  expect(h.map((x) => x.text)).toEqual(["Top", "Mid", "Deep", "End", "Extra"]);
  const rows = h.map((x) => x.row);
  expect([...rows].sort((a, b) => a - b)).toEqual(rows);
  expect(new Set(rows).size).toBe(rows.length);
  expect(ref.current?.scrollToHeading("deep")).toBe(true);
});
