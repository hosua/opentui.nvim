// The widgets a plugin app can use from "opentui-nvim": MdView (links, keys, history, legend),
// Tree and SectionList, drawn inside an AppWindow of the real app host with a scripted Rpc.
import { afterEach, describe, expect, test } from "bun:test";
import { readFileSync } from "node:fs";
import { join } from "node:path";
import type { KeyInput } from "@opentui/core/testing";
import { testRender } from "@opentui/react/test-utils";
import { act, type ReactNode, useState } from "react";
import { AppHost } from "../src/host/App.tsx";
import { AppWindow, MdView, type PriorityItem, SectionList, Tree } from "../src/lib/index.ts";
import type { Handler, Rpc } from "../src/lib/rpc.ts";
import { loadThemeFile } from "../src/lib/theme.ts";

(globalThis as { IS_REACT_ACT_ENVIRONMENT?: boolean }).IS_REACT_ACT_ENVIRONMENT = true;

const theme = loadThemeFile(join(import.meta.dir, "fixtures/theme_pinned.json"));
const fx = (name: string) => JSON.parse(readFileSync(join(import.meta.dir, "fixtures", name), "utf8"));

function fakeRpc() {
  const handlers = new Map<string, Set<Handler>>();
  const notes: { name: string; payload: Record<string, unknown> }[] = [];
  const rpc: Rpc = {
    live: true,
    session: "s-test",
    chan: 7,
    notify: (name, payload) => void notes.push({ name, payload: payload as Record<string, unknown> }),
    request: async () => ({ ok: true }),
    on(name, fn) {
      const set = handlers.get(name) ?? new Set<Handler>();
      handlers.set(name, set);
      set.add(fn);
      return () => set.delete(fn);
    },
    pending: () => 0,
    idle: () => Promise.resolve(),
    close() {},
  };
  const send = (name: string, payload: Record<string, unknown>) => {
    for (const fn of handlers.get(name) ?? []) fn(payload, { v: 1, session: "s-test", name, payload } as never);
  };
  return { rpc, notes, send };
}

let open: { renderer: { destroy(): void } } | null = null;
afterEach(() => open?.renderer.destroy());

async function run(main: () => ReactNode, size = { w: 70, h: 16 }) {
  const f = fakeRpc();
  const setup = await testRender(<AppHost rpc={f.rpc} main={main} theme={theme} size={size} onExit={() => {}} />, {
    width: size.w,
    height: size.h,
  });
  open = setup;
  const tick = async () => {
    await act(async () => {
      await new Promise((r) => setTimeout(r, 0));
      await setup.renderOnce();
    });
    await act(async () => {
      await setup.renderOnce();
    });
  };
  await tick();
  await act(async () =>
    f.send("mount", {
      spec: { kind: "app", id: "c", title: "Components", entry: "/x.tsx", args: {}, handlers: [] },
      theme: { tokens: theme.tokens, transparent: false, truecolor: true },
      size: { width: size.w, height: size.h },
      capabilities: { truecolor: true },
    }),
  );
  await tick();
  const frame = async () => {
    await tick();
    return setup.captureCharFrame().replace(/\n$/, "");
  };
  const press = async (...keys: string[]) => {
    for (const k of keys) {
      await act(async () => {
        const named: Record<string, KeyInput> = { return: "RETURN", escape: "ESCAPE", tab: "TAB" };
        setup.mockInput.pressKey(named[k] ?? k);
      });
      await tick();
    }
  };
  const legend = () => {
    const l = f.notes.filter((n) => n.name === "legend").at(-1)?.payload as { items: PriorityItem[] } | undefined;
    return l?.items ?? [];
  };
  return { ...f, frame, press, legend };
}

const PAGES: Record<string, string> = {
  "a.md": "# Page A\n\nGo to [b](b.md) or [c](c.md).",
  "b.md": "# Page B\n\nBack to [a](a.md).",
  "c.md": "# Page C\n\nNothing here.",
};

/** A tiny doc viewer: links open pages, H and L walk the history, `i` opens the index. */
function Viewer() {
  const [stack, setStack] = useState({ past: [] as string[], at: "a.md", future: [] as string[] });
  const [legend, setLegend] = useState<PriorityItem[]>([]);
  const go = (to: string) => setStack((s) => ({ past: [...s.past, s.at], at: to, future: [] }));
  return (
    <AppWindow legend={legend}>
      {(inner) => (
        <MdView
          content={PAGES[stack.at] ?? ""}
          title={stack.at}
          legend={false}
          truecolor
          header={false}
          size={inner}
          onQuit={() => {}}
          onLegend={setLegend}
          onLink={(l) => go(l.href)}
          history={{
            canBack: stack.past.length > 0,
            canForward: stack.future.length > 0,
            onBack: () => setStack((s) => ({ past: s.past.slice(0, -1), at: s.past.at(-1) as string, future: [s.at, ...s.future] })),
            onForward: () => setStack((s) => ({ past: [...s.past, s.at], at: s.future[0] as string, future: s.future.slice(1) })),
          }}
        />
      )}
    </AppWindow>
  );
}

describe("MdView in an app", () => {
  test("follows links, goes back and forward, and the legend lists H and L only while they work", async () => {
    const a = await run(() => <Viewer />);
    expect(await a.frame()).toContain("Page A");
    expect(a.legend().map((i) => i.key)).not.toContain("H");
    await a.press("tab", "return");
    expect(await a.frame()).toContain("Page B");
    expect(a.legend().map((i) => i.key)).toContain("H");
    expect(a.legend().map((i) => i.key)).not.toContain("L");
    await a.press("H");
    expect(await a.frame()).toContain("Page A");
    expect(a.legend().map((i) => i.key)).toContain("L");
    await a.press("L");
    expect(await a.frame()).toContain("Page B");
  });
});

function TreeApp({ effects }: { effects: unknown[] }) {
  const [legend, setLegend] = useState<PriorityItem[]>([]);
  return (
    <AppWindow legend={legend}>
      {(inner) => <Tree spec={fx("tree_demo.json")} size={inner} onEffect={(e) => effects.push(e)} onLegend={setLegend} />}
    </AppWindow>
  );
}

function ListApp() {
  const [legend, setLegend] = useState<PriorityItem[]>([]);
  return (
    <AppWindow legend={legend}>
      {(inner) => (
        <SectionList spec={{ ...fx("list_preview.json"), preview: undefined }} size={inner} onEffect={() => {}} onLegend={setLegend} />
      )}
    </AppWindow>
  );
}

describe("Tree and SectionList in an app", () => {
  test("a Tree takes keys, answers with effects and publishes its legend", async () => {
    const effects: unknown[] = [];
    const a = await run(() => <TreeApp effects={effects} />);
    const f = await a.frame();
    expect(f).toContain("src");
    expect(f).toContain("main.ts");
    await a.press("j", "return");
    expect(JSON.stringify(effects)).toContain("src/main.ts");
    expect(a.legend().length).toBeGreaterThan(1);
  });

  test("a SectionList draws its rows inside the app window", async () => {
    const a = await run(() => <ListApp />);
    const f = await a.frame();
    expect(f.trim().length).toBeGreaterThan(20);
    expect(a.legend().some((i) => i.key === "q")).toBe(true);
  });
});
