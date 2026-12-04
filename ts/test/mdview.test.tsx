// The markdown viewer through OpenTUI's test renderer: layout, the legend, keys, search.
import { afterEach, describe, expect, test } from "bun:test";
import { readFileSync } from "node:fs";
import { join } from "node:path";
import type { KeyInput } from "@opentui/core/testing";
import { testRender } from "@opentui/react/test-utils";
import { act } from "react";
import type { PriorityItem } from "../src/lib/legend.ts";
import { extractLinks, type MdLink, stepLink } from "../src/lib/md_links.ts";
import { MdView, type MdViewProps, mdLegend } from "../src/lib/mdview.tsx";

(globalThis as { IS_REACT_ACT_ENVIRONMENT?: boolean }).IS_REACT_ACT_ENVIRONMENT = true;

const doc = readFileSync(join(import.meta.dir, "fixtures/doc.md"), "utf8");
let open: { renderer: { destroy(): void } } | null = null;
afterEach(() => open?.renderer.destroy());

async function mount(w: number, h: number, props: Partial<MdViewProps> = {}) {
  const setup = await testRender(
    <MdView content={doc} title="Fixture" legend={props.legend ?? true} truecolor onQuit={props.onQuit ?? (() => {})} {...props} />,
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
        const named: Record<string, KeyInput> = { return: "RETURN", escape: "ESCAPE", backspace: "BACKSPACE", tab: "TAB" };
        if (k === "S-tab") setup.mockInput.pressKey("TAB", { shift: true });
        else if (k.startsWith("C-")) setup.mockInput.pressKey(k.slice(2), { ctrl: true });
        else if (k.startsWith("A-")) setup.mockInput.pressKey(k.slice(2), { meta: true });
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
  const lines = () => setup.captureCharFrame().match(/Paragraph \d+\./g) ?? [];
  return { frame, press, lines };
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
    expect(await frame()).toContain("window too small");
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

const PAGE = [
  "# Page",
  "",
  "See [one](docs/one.md) and `[no](code)` here.",
  "",
  "```md",
  "[fenced](nope)",
  "```",
  "",
  "Then <https://example.com/two> and [three](#three).",
  "",
  ...Array.from({ length: 40 }, (_, i) => `Filler line ${i + 1}.\n`),
  "## Three",
  "",
  "The end, with [last](last.md).",
].join("\n");

const DOC_LONG = Array.from({ length: 80 }, (_, i) => `Paragraph ${i + 1}.\n`).join("\n");

describe("md links", () => {
  test("extractLinks reads inline links and autolinks, never code", () => {
    const l = extractLinks(PAGE);
    expect(l.map((x) => x.href)).toEqual(["docs/one.md", "https://example.com/two", "#three", "last.md"]);
    expect(l.map((x) => x.text)).toEqual(["one", "https://example.com/two", "three", "last"]);
    expect(l.map((x) => x.index)).toEqual([0, 1, 2, 3]);
    expect(l[0]?.line).toBe(2);
  });

  test("images are not links, titles and angle targets are handled", () => {
    const l = extractLinks("![img](a.png) [t](<b c.md> \"title\") [u](d.md 'x')");
    expect(l.map((x) => x.href)).toEqual(["b c.md", "d.md"]);
  });

  test("stepLink wraps in both directions and survives an empty page", () => {
    expect(stepLink(3, -1, 1)).toBe(0);
    expect(stepLink(3, -1, -1)).toBe(2);
    expect(stepLink(3, 2, 1)).toBe(0);
    expect(stepLink(3, 0, -1)).toBe(2);
    expect(stepLink(0, -1, 1)).toBe(-1);
  });

  test("without onLink there are no link keys and no link legend", async () => {
    const seen: PriorityItem[][] = [];
    const { press, frame } = await mount(100, 20, { content: PAGE, onLegend: (i) => seen.push(i) });
    await press("tab");
    expect(await frame()).not.toContain("→");
    expect(seen.at(-1)?.some((i) => i.key === "enter")).toBe(false);
  });

  test("Tab moves to the next link, shows its target, scrolls to it; S-Tab goes back; Enter follows", async () => {
    const followed: MdLink[] = [];
    const { press, frame } = await mount(100, 20, { content: PAGE, onLink: (l) => followed.push(l) });
    await press("tab");
    expect(await frame()).toContain("1/4  one  →  docs/one.md");
    await press("tab", "tab", "tab");
    const f = await frame();
    expect(f).toContain("4/4  last  →  last.md");
    expect(f).toContain("The end, with");
    await press("tab");
    expect(await frame()).toContain("1/4  one");
    await press("S-tab");
    expect(await frame()).toContain("4/4  last");
    await press("return");
    expect(followed.map((l) => l.href)).toEqual(["last.md"]);
  });

  test("Enter with no link chosen does nothing", async () => {
    const followed: MdLink[] = [];
    const { press } = await mount(100, 20, { content: PAGE, onLink: (l) => followed.push(l) });
    await press("return");
    expect(followed).toEqual([]);
  });

  test("the link handler gets an api that can read and set the scroll position", async () => {
    let top = -1;
    const { press, frame } = await mount(100, 20, {
      content: PAGE,
      onLink: (_l, api) => {
        top = api.scrollTop();
        api.scrollTo(0);
      },
    });
    await press("tab", "tab", "tab", "tab", "return");
    expect(top).toBeGreaterThan(10);
    expect(await frame()).toContain("Page");
  });
});

describe("md keys and history", () => {
  test("a plugin key runs with the api, is listed, and wins over the viewer's own key", async () => {
    const ran: string[] = [];
    const seen: PriorityItem[][] = [];
    const { press } = await mount(100, 20, {
      content: PAGE,
      onLegend: (i) => seen.push(i),
      keys: [
        { key: "s", desc: "source", run: (api) => ran.push(`s:${api.links.length}`) },
        { key: "j", desc: "mine", run: () => ran.push("j"), hidden: true },
      ],
    });
    await press("s", "j");
    expect(ran).toEqual(["s:0", "j"]);
    const last = seen.at(-1) ?? [];
    expect(last.find((i) => i.key === "s")?.desc).toBe("source");
    expect(last.some((i) => i.desc === "mine")).toBe(false);
  });

  test("keys are not taken while the search prompt is open", async () => {
    const ran: string[] = [];
    const { press, frame } = await mount(100, 20, { content: PAGE, keys: [{ key: "s", desc: "source", run: () => ran.push("s") }] });
    await press("/", "s", "q", "return");
    expect(ran).toEqual([]);
    expect(await frame()).toContain("Pattern not found: sq");
  });

  test("H and L call the history hooks only while they can; the legend lists them the same way", async () => {
    const calls: string[] = [];
    const hist = (canBack: boolean, canForward: boolean) => ({
      canBack,
      canForward,
      onBack: () => calls.push("back"),
      onForward: () => calls.push("forward"),
    });
    const a = await mount(100, 20, { content: PAGE, history: hist(false, false) });
    await a.press("H", "L");
    expect(calls).toEqual([]);
    open?.renderer.destroy();
    const b = await mount(100, 20, { content: PAGE, history: hist(true, true) });
    await b.press("H", "L");
    expect(calls).toEqual(["back", "forward"]);
    const keys = (h: ReturnType<typeof hist>) => mdLegend({ links: false, history: h }).map((i) => i.key);
    expect(keys(hist(false, false))).not.toContain("H");
    expect(keys(hist(true, false))).toContain("H");
    expect(keys(hist(true, false))).not.toContain("L");
    expect(keys(hist(false, true))).toContain("L");
  });

  test("initialScroll restores a saved position", async () => {
    const { frame } = await mount(100, 20, { content: PAGE, initialScroll: 30 });
    await new Promise((r) => setTimeout(r, 80));
    const f = await frame();
    expect(f).not.toContain("# Page");
    expect(f).toContain("Filler");
  });

  test("a size and header=false draw inside an app window", async () => {
    const { frame } = await mount(100, 30, { content: PAGE, size: { w: 60, h: 12 }, header: false, legend: false, title: "T" });
    const lines = (await frame()).split("\n");
    expect(lines[0]).toContain("Page");
    expect(lines.filter((l) => l.trim() !== "").length).toBeLessThanOrEqual(12);
  });

  test("the legend lists every plugin key and the link keys, quit last, none empty", () => {
    const l = mdLegend({ links: true, selected: true, keys: [{ key: "s", desc: "source", run: () => {} }] });
    expect(l.at(-1)?.key).toBe("q/Esc");
    expect(l.map((i) => i.key)).toEqual(expect.arrayContaining(["tab/S-tab", "enter", "s"]));
    for (const i of l) expect(i.desc).not.toBe("");
  });
});

describe("md view: ⏎ and unbound Alt keys", () => {
  test("⏎ follow is listed only once Tab has chosen a link", async () => {
    const seen: PriorityItem[][] = [];
    const { press } = await mount(100, 20, { content: PAGE, onLink: () => {}, onLegend: (i) => seen.push(i) });
    const has = (k: string) => seen.at(-1)?.some((i) => i.key === k);
    expect(has("tab/S-tab")).toBe(true);
    expect(has("enter")).toBe(false);
    await press("tab");
    expect(has("enter")).toBe(true);
    expect(mdLegend({ links: true }).some((i) => i.key === "enter")).toBe(false);
  });

  test("an unbound Alt key does not touch a pending count or a pending g", async () => {
    const a = await mount(100, 20, { content: DOC_LONG });
    await a.press("5", "A-j", "j");
    const five = a.lines();
    await a.press("g", "g");
    await a.press("5", "j");
    expect(a.lines()).toEqual(five);
    expect(five.length).toBeGreaterThan(0);
    expect(five[0]).not.toBe("Paragraph 1.");
  });
});
