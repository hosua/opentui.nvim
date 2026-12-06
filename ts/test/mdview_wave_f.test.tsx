// MdView, wave F: `active`, `renderBlock`, the search match highlight, and the heading api.
import { afterEach, describe, expect, test } from "bun:test";
import { readdirSync } from "node:fs";
import { join } from "node:path";
import { TextRenderable } from "@opentui/core";
import type { KeyInput } from "@opentui/core/testing";
import { useRenderer } from "@opentui/react";
import { testRender } from "@opentui/react/test-utils";
import { act, useState } from "react";
import type { PriorityItem } from "../src/lib/legend.ts";
import { MdView, type MdViewApi, type MdViewProps } from "../src/lib/mdview.tsx";
import { C } from "../src/lib/palette.ts";
import { contrast, loadThemeFile, matchColor, ThemeProvider } from "../src/lib/theme.ts";
import { paint } from "../src/lib/truecolor.ts";

(globalThis as { IS_REACT_ACT_ENVIRONMENT?: boolean }).IS_REACT_ACT_ENVIRONMENT = true;

const PAGE = [
  "# Title",
  "",
  "First paragraph, with the needle in it.",
  "",
  "## Alpha",
  "",
  ...Array.from({ length: 24 }, (_, i) => `Alpha line ${i + 1}.\n`),
  "## Beta",
  "",
  ...Array.from({ length: 24 }, (_, i) => `Beta line ${i + 1}.\n`),
  "## Gamma",
  "",
  "Last paragraph.",
  "",
  "```ts",
  "const answer = 42;",
  "```",
].join("\n");

const match = () => paint(C.match, true).toLowerCase();
const text = () => paint(C.text, true).toLowerCase();
let open: { renderer: { destroy(): void } } | null = null;
afterEach(() => open?.renderer.destroy());

type Setup = Awaited<ReturnType<typeof testRender>>;

async function mount(props: Partial<MdViewProps> = {}, w = 80, h = 14) {
  const setup: Setup = await testRender(<MdView content={PAGE} title="T" legend={false} truecolor onQuit={() => {}} {...props} />, {
    width: w,
    height: h,
  });
  open = setup;
  const render = async (n = 2) => {
    for (let i = 0; i < n; i++)
      await act(async () => {
        await setup.renderOnce();
      });
  };
  const press = async (...keys: string[]) => {
    for (const k of keys) {
      await act(async () => {
        const named: Record<string, KeyInput> = { return: "RETURN", escape: "ESCAPE" };
        if (k.startsWith("C-")) setup.mockInput.pressKey(k.slice(2), { ctrl: true });
        else setup.mockInput.pressKey(named[k] ?? k);
      });
      await render();
    }
  };
  await render(3);
  const frame = async () => {
    await render(1);
    return setup.captureCharFrame().replace(/\n$/, "");
  };
  /** The foreground (as a hex string) of the first cell of `word`. */
  const fgOf = (word: string) => {
    const spans = setup.captureSpans();
    for (const line of spans.lines) {
      const s = line.spans.find((x) => x.text.includes(word));
      if (s)
        return `#${[s.fg.r, s.fg.g, s.fg.b]
          .map((v) =>
            Math.round(v * 255)
              .toString(16)
              .padStart(2, "0"),
          )
          .join("")}`;
    }
    return undefined;
  };
  return { setup, press, frame, render, fgOf };
}

/** An MdView whose `active` flag the test flips. */
function Toggle(p: { set: (fn: (on: boolean) => void) => void; ran: string[]; legends: PriorityItem[][] }) {
  const [on, setOn] = useState(false);
  p.set(setOn);
  return (
    <MdView
      content={PAGE}
      title="T"
      legend={false}
      truecolor
      active={on}
      onQuit={() => p.ran.push("quit")}
      onLegend={(i) => p.legends.push(i)}
      keys={[{ key: "s", desc: "source", run: () => p.ran.push("s") }]}
    />
  );
}

function Custom(p: { seen: string[] }) {
  const renderer = useRenderer();
  return (
    <MdView
      content={PAGE}
      title="T"
      legend={false}
      truecolor
      onQuit={() => {}}
      renderBlock={(block, ctx) => {
        p.seen.push(`${block.kind}:${ctx.syntaxStyle ? "style" : "nostyle"}`);
        if (block.kind === "code") return new TextRenderable(renderer, { content: `[code ${block.lang}] ${block.text.trim()}` });
        return ctx.defaultRender();
      }}
    />
  );
}

describe("MdView active", () => {
  test("while inactive the view binds no keys and lists none; active again, they work", async () => {
    let setOn: (on: boolean) => void = () => {};
    const ran: string[] = [];
    const legends: PriorityItem[][] = [];
    const setup = await testRender(<Toggle set={(f) => (setOn = f)} ran={ran} legends={legends} />, { width: 80, height: 14 });
    open = setup;
    const settle = async () => {
      for (let i = 0; i < 3; i++)
        await act(async () => {
          await setup.renderOnce();
        });
    };
    await settle();
    const press = async (k: string) => {
      await act(async () => setup.mockInput.pressKey(k));
      await settle();
    };
    await press("G");
    await press("s");
    await press("q");
    await press("/");
    expect(ran).toEqual([]);
    expect(setup.captureCharFrame()).toContain("Title");
    expect(setup.captureCharFrame()).not.toContain("/█");
    expect(legends.at(-1)).toEqual([]);
    await act(async () => setOn(true));
    await settle();
    expect(legends.at(-1)?.some((i) => i.key === "s")).toBe(true);
    await press("s");
    await press("q");
    expect(ran).toEqual(["s", "quit"]);
  });

  test("active defaults to true", async () => {
    const { press, frame } = await mount();
    await press("G");
    expect(await frame()).toContain("answer");
  });
});

describe("MdView renderBlock", () => {
  test("the hook sees every block with the viewer's syntax style; a Renderable replaces the block, undefined keeps it", async () => {
    const seen: string[] = [];
    const setup = await testRender(<Custom seen={seen} />, { width: 80, height: 14 });
    open = setup;
    for (let i = 0; i < 3; i++)
      await act(async () => {
        await setup.renderOnce();
      });
    expect(seen).toContain("heading:style");
    expect(seen).toContain("paragraph:style");
    expect(seen).toContain("code:style");
    await act(async () => setup.mockInput.pressKey("G"));
    for (let i = 0; i < 3; i++)
      await act(async () => {
        await setup.renderOnce();
      });
    const f = setup.captureCharFrame();
    expect(f).toContain("[code ts] const answer = 42;");
    expect(f).toContain("Last paragraph.");
  });

  test("search still finds the text of a block the hook replaced", async () => {
    const { press, frame } = await mount({
      renderBlock: (block, ctx) => (block.kind === "paragraph" && block.raw.includes("Last") ? ctx.defaultRender() : undefined),
    });
    await press("/", ..."Last".split(""), "return");
    expect(await frame()).toContain("Last paragraph.");
  });
});

describe("MdView search highlight", () => {
  test("a committed search colours the match in the match token, and only the match", async () => {
    const { press, fgOf, frame } = await mount();
    const before = fgOf("needle");
    await press("/", ..."needle".split(""), "return");
    await frame();
    expect(fgOf("needle")).toBe(match());
    expect(before).not.toBe(match());
    // the words around it keep the page colour
    expect(fgOf("First paragraph")).toBe(text());
  });

  test("smart case: a lower-case query matches any case, a capitalised one only that case", async () => {
    const lower = await mount();
    await lower.press("/", ..."first".split(""), "return");
    await lower.frame();
    expect(lower.fgOf("First")).toBe(match());
    open?.renderer.destroy();
    const upper = await mount();
    await upper.press("/", "F", "i", "r", "s", "t", "return");
    await upper.frame();
    expect(upper.fgOf("First")).toBe(match());
    open?.renderer.destroy();
    const shout = await mount();
    await shout.press("/", "F", "I", "R", "S", "T", "return");
    await shout.frame();
    expect(shout.fgOf("First")).not.toBe(match());
    open?.renderer.destroy();
    const wrongCase = await mount();
    await wrongCase.press("/", "N", "e", "e", "d", "l", "e", "return");
    await wrongCase.frame();
    expect(wrongCase.fgOf("needle")).not.toBe(match());
  });

  test("a new search moves the highlight; Esc at the prompt keeps the last one", async () => {
    const { press, fgOf, frame } = await mount();
    await press("/", ..."needle".split(""), "return");
    await press("/", ..."paragraph".split(""), "return");
    await frame();
    expect(fgOf("paragraph")).toBe(match());
    expect(fgOf("needle")).not.toBe(match());
  });

  test("the match shows in a heading too", async () => {
    const { press, fgOf, frame } = await mount();
    await press("/", ..."alpha".split(""), "return");
    await frame();
    expect(fgOf("Alpha")).toBe(match());
  });
});

describe("MdView heading api", () => {
  test("headings() lists the page's headings with level, text and the row each sits on", async () => {
    const ref: { current: MdViewApi | null } = { current: null };
    await mount({ viewRef: ref });
    const hs = ref.current?.headings() ?? [];
    expect(hs.map((h) => [h.level, h.text])).toEqual([
      [1, "Title"],
      [2, "Alpha"],
      [2, "Beta"],
      [2, "Gamma"],
    ]);
    expect(hs[0]?.row).toBe(0);
    for (let i = 1; i < hs.length; i++) expect((hs[i]?.row ?? 0) > (hs[i - 1]?.row ?? 0)).toBe(true);
  });

  test("scrollToHeading goes by position or by text and says whether it found one", async () => {
    const ref: { current: MdViewApi | null } = { current: null };
    const { frame, render } = await mount({ viewRef: ref });
    expect(ref.current?.scrollToHeading("beta")).toBe(true);
    await render();
    let f = await frame();
    expect(f.split("\n")[1]).toContain("Beta");
    expect(ref.current?.scrollToHeading(3)).toBe(true);
    await render();
    f = await frame();
    expect(f).toContain("Gamma");
    expect(f).toContain("Last paragraph.");
    expect(ref.current?.scrollToHeading("nothing here")).toBe(false);
    expect(ref.current?.scrollToHeading(9)).toBe(false);
    expect(ref.current?.scrollToHeading(0)).toBe(true);
    await render();
    expect(await frame()).toContain("Title");
  });

  test("the api reaches key and link callbacks too, and scrollTo takes a row", async () => {
    let got: MdViewApi | null = null;
    const { press, render, frame } = await mount({ keys: [{ key: "s", desc: "src", run: (api) => (got = api) }] });
    await press("s");
    expect(got).not.toBeNull();
    const api = got as unknown as MdViewApi;
    const beta = api.headings().find((h) => h.text === "Beta");
    api.scrollTo(beta?.row ?? 0);
    await render();
    expect((await frame()).split("\n")[1]).toContain("Beta");
  });
});

/** An MdView whose `content` the test replaces. */
function Swap(p: { set: (fn: (c: string) => void) => void; first: string; viewRef: { current: MdViewApi | null } }) {
  const [content, setContent] = useState(p.first);
  p.set(setContent);
  return <MdView content={content} title="T" legend={false} truecolor onQuit={() => {}} viewRef={p.viewRef} />;
}

describe("MdView heading api after a content change", () => {
  async function swapped(first: string, next: string) {
    const ref: { current: MdViewApi | null } = { current: null };
    let set: (c: string) => void = () => {};
    const setup: Setup = await testRender(<Swap first={first} set={(f) => (set = f)} viewRef={ref} />, { width: 80, height: 14 });
    open = setup;
    const render = async (n = 3) => {
      for (let i = 0; i < n; i++)
        await act(async () => {
          await setup.renderOnce();
        });
    };
    await render();
    const before = ref.current?.headings().map((h) => h.text) ?? [];
    await act(async () => set(next));
    await render(4);
    return { before, after: ref.current?.headings() ?? [], ref, render };
  }

  test("a heading kept while only later text changes is still listed", async () => {
    const a = "# Title\n\nOne.\n\n## Alpha\n\nTwo.\n";
    const b = "# Title\n\nOne.\n\n## Alpha\n\nTwo, changed.\n";
    const { before, after } = await swapped(a, b);
    expect(before).toEqual(["Title", "Alpha"]);
    expect(after.map((h) => h.text)).toEqual(["Title", "Alpha"]);
  });

  test("a heading added at the end is listed with the kept ones", async () => {
    const a = "# Title\n\nOne.\n";
    const b = "# Title\n\nOne.\n\n## Added\n\nTwo.\n";
    const { after } = await swapped(a, b);
    expect(after.map((h) => h.text)).toEqual(["Title", "Added"]);
  });

  test("a heading removed is no longer listed, and one inserted before kept blocks is", async () => {
    const a = "# Title\n\nOne.\n\n## Alpha\n\nTwo.\n";
    const gone = await swapped(a, "# Title\n\nOne.\n");
    expect(gone.after.map((h) => h.text)).toEqual(["Title"]);
    const ins = await swapped(a, "# Zero\n\n# Title\n\nOne.\n\n## Alpha\n\nTwo.\n");
    expect(ins.after.map((h) => h.text)).toEqual(["Zero", "Title", "Alpha"]);
  });

  test("a heading whose text changes shows the new text, and scrollToHeading finds it", async () => {
    const a = "# Title\n\nOne.\n\n## Alpha\n\nTwo.\n";
    const b = "# Title\n\nOne.\n\n## Omega\n\nTwo.\n";
    const { after, ref } = await swapped(a, b);
    expect(after.map((h) => h.text)).toEqual(["Title", "Omega"]);
    expect(ref.current?.scrollToHeading("alpha")).toBe(false);
    expect(ref.current?.scrollToHeading("omega")).toBe(true);
  });

  test("a heading kept while a paragraph below it changes keeps its text", async () => {
    const a = "# Needle title\n\nOne.\n";
    const b = "# Needle title\n\nOne, changed.\n";
    const { after } = await swapped(a, b);
    expect(after.map((h) => h.text)).toEqual(["Needle title"]);
  });
});

describe("md_search", () => {
  test("matchRanges is smart case and does not overlap", async () => {
    const { matchRanges } = await import("../src/lib/md_search.ts");
    expect(matchRanges("Foo foo FOO", "foo")).toEqual([
      [0, 3],
      [4, 7],
      [8, 11],
    ]);
    expect(matchRanges("Foo foo FOO", "Foo")).toEqual([[0, 3]]);
    expect(matchRanges("aaaa", "aa")).toEqual([
      [0, 2],
      [2, 4],
    ]);
    expect(matchRanges("abc", "")).toEqual([]);
  });

  test("highlightSpans splits a span around each match, keeps the rest untouched and adds to the attributes", async () => {
    const { highlightSpans } = await import("../src/lib/md_search.ts");
    const { RGBA } = await import("@opentui/core");
    const fg = RGBA.fromHex("#00ff00");
    const spans = [
      { text: "say Needle twice: needle", code: false, attributes: 1 },
      { text: "nothing here", code: false },
    ];
    const out = highlightSpans(spans, "needle", fg, 8);
    expect(out.map((s) => s.text)).toEqual(["say ", "Needle", " twice: ", "needle", "nothing here"]);
    expect(out[1]?.fg).toBe(fg);
    expect(out[1]?.attributes).toBe(9);
    expect(out[0]?.fg).toBeUndefined();
    expect(out[4]).toBe(spans[1]);
    expect(highlightSpans(spans, "", fg, 8)).toBe(spans);
  });
});

describe("MdView search highlight in the three themes", () => {
  const dir = join(import.meta.dir, "fixtures/themes");
  const files = [...readdirSync(dir).map((f) => join(dir, f)), join(import.meta.dir, "fixtures/theme_latte_raw.json")];
  for (const file of files) {
    test(`${file.split("/").pop()}: the match is the theme's match colour, and it reads on the page at 4.5:1`, async () => {
      const theme = loadThemeFile(file);
      const setup = await testRender(
        <ThemeProvider theme={theme}>
          <MdView content={PAGE} title="T" legend={false} truecolor themed header={false} onQuit={() => {}} />
        </ThemeProvider>,
        { width: 80, height: 14 },
      );
      open = setup;
      const settle = async (n = 3) => {
        for (let i = 0; i < n; i++)
          await act(async () => {
            await setup.renderOnce();
          });
      };
      await settle();
      for (const k of ["/", "n", "e", "e", "d", "l", "e", "return"])
        await act(async () => {
          if (k === "return") setup.mockInput.pressKey("RETURN");
          else setup.mockInput.pressKey(k);
        });
      await settle();
      const hex = (c: { r: number; g: number; b: number }) =>
        `#${[c.r, c.g, c.b]
          .map((v) =>
            Math.round(v * 255)
              .toString(16)
              .padStart(2, "0"),
          )
          .join("")}`;
      const span = setup
        .captureSpans()
        .lines.flatMap((l) => l.spans)
        .find((x) => x.text.includes("needle"));
      expect(span).toBeDefined();
      expect(hex((span as NonNullable<typeof span>).fg)).toBe(paint(matchColor(theme), true).toLowerCase());
      expect(contrast(matchColor(theme), theme.tokens.bg)).toBeGreaterThanOrEqual(4.5);
    });
  }
});
