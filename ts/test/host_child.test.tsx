// A window Lua stacks on another one is drawn inside the parent's process: `child_open` on the parent's
// session makes an overlay with its own Rpc (the same socket, another session), the keyboard goes to the
// overlay while it is open and back to the parent when it ends (`closing`, then `child_closed`), and a
// `child_drop` takes it away without asking. A scripted Rpc stands in for Neovim and records, per
// session, what the process sent.
import { afterEach, describe, expect, test } from "bun:test";
import { join } from "node:path";
import type { KeyInput } from "@opentui/core/testing";
import { testRender } from "@opentui/react/test-utils";
import { act } from "react";
import { HostApp, overlayBox } from "../src/host/Host.tsx";
import type { Handler, Rpc } from "../src/lib/rpc.ts";
import { loadThemeFile } from "../src/lib/theme.ts";

(globalThis as { IS_REACT_ACT_ENVIRONMENT?: boolean }).IS_REACT_ACT_ENVIRONMENT = true;

const theme = loadThemeFile(join(import.meta.dir, "fixtures/theme_pinned.json"));
const THEME = { tokens: theme.tokens, transparent: false, truecolor: true };

type Sent = { session: string; kind: "notify" | "request"; name: string; payload: Record<string, unknown> };

/** One connection: every session on it records what was sent, and `send` plays Lua for a session. */
function net(opts: { children?: boolean } = {}) {
  const sent: Sent[] = [];
  const handlers = new Map<string, Map<string, Set<Handler>>>();
  const speak = (session: string): Rpc => {
    const mine = new Map<string, Set<Handler>>();
    handlers.set(session, mine);
    return {
      live: true,
      session,
      chan: 7,
      notify: (name, payload) => void sent.push({ session, kind: "notify", name, payload: payload as Record<string, unknown> }),
      request: async (name, payload) => {
        sent.push({ session, kind: "request", name, payload: payload as Record<string, unknown> });
        return { ok: true };
      },
      on(name, fn) {
        const set = mine.get(name) ?? new Set<Handler>();
        mine.set(name, set);
        set.add(fn);
        return () => set.delete(fn);
      },
      pending: () => 0,
      idle: () => Promise.resolve(),
      ...(opts.children === false || session !== "root" ? {} : { child: speak }),
      close() {
        if (handlers.get(session) === mine) handlers.delete(session);
      },
    };
  };
  const send = (session: string, name: string, payload: Record<string, unknown>) => {
    for (const fn of handlers.get(session)?.get(name) ?? []) fn(payload, { v: 1, session, name, payload } as never);
  };
  return { root: speak("root"), sent, send, has: (s: string) => handlers.has(s) };
}

const list = (id: string, title: string, rows: string[]) => ({
  kind: "list",
  id,
  title,
  sections: [{ id: "s", title: "S", rows: rows.map((r) => ({ id: r, label: r })) }],
});
const mount = (spec: object) => ({ spec, theme: THEME, size: { width: 60, height: 20 }, capabilities: { truecolor: true } });

let open: { renderer: { destroy(): void } } | null = null;
afterEach(() => open?.renderer.destroy());

async function start(opts: { children?: boolean } = {}) {
  const n = net(opts);
  const size = { w: 60, h: 20 };
  const setup = await testRender(<HostApp rpc={n.root} theme={theme} size={size} onExit={() => {}} />, { width: size.w, height: size.h });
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
  const send = async (session: string, name: string, payload: Record<string, unknown>) => {
    await act(async () => n.send(session, name, payload));
    await tick();
  };
  const press = async (...keys: string[]) => {
    for (const k of keys) {
      await act(async () => {
        const named: Record<string, KeyInput> = { return: "RETURN", escape: "ESCAPE" };
        setup.mockInput.pressKey(named[k] ?? k);
      });
      await tick();
    }
  };
  const frame = async () => {
    await tick();
    return setup.captureCharFrame();
  };
  await tick();
  await send("root", "mount", mount(list("parent", "Parent", ["alpha", "beta", "gamma"])));
  const events = (session: string) => n.sent.filter((s) => s.session === session && s.name === "event").map((s) => s.payload);
  return { ...n, setup, tick, send, press, frame, events };
}

describe("a window stacked on another", () => {
  test("the host says it can draw them", async () => {
    const a = await start();
    const hello = a.sent.find((s) => s.session === "root" && s.name === "hello");
    expect(hello?.payload.features).toEqual(["child"]);
  });

  test("a test double without child() offers no feature and ignores child_open", async () => {
    const a = await start({ children: false });
    expect(a.sent.find((s) => s.name === "hello")?.payload.features).toBeUndefined();
    await a.send("root", "child_open", { child: "kid", width: 30, height: 8 });
    expect(a.has("kid")).toBe(false);
    expect(await a.frame()).not.toContain("Palette");
  });

  test("child_open draws it over the parent, with its own border, title and a hello of its own", async () => {
    const a = await start();
    await a.send("root", "child_open", { child: "kid", width: 30, height: 8 });
    const hello = a.sent.find((s) => s.session === "kid" && s.name === "hello");
    expect(hello?.payload).toMatchObject({ kind: "host", chan: 7 });
    expect(hello?.payload.features).toBeUndefined();
    await a.send("kid", "mount", mount(list("palette", "Palette", ["one", "two"])));
    const f = await a.frame();
    expect(f).toContain("Palette");
    expect(f).toContain("one");
    expect(f).toContain("╭");
    // the parent is still behind it
    expect(f).toContain("alpha");
    expect(a.events("kid")).toContainEqual({ action: "ready" });
  });

  test("keys go to the child while it is open, and to the parent again after it ends", async () => {
    const a = await start();
    await a.send("root", "child_open", { child: "kid", width: 30, height: 8 });
    await a.send("kid", "mount", mount(list("palette", "Palette", ["one", "two"])));
    await a.press("j", "j", "return");
    const kid = a.events("kid").filter((e) => e.action === "select");
    expect(kid).toEqual([expect.objectContaining({ row: "two" })]);
    expect(a.events("root").filter((e) => e.action === "select")).toEqual([]);
    // the user closes the child: closing (a request), then child_closed
    await a.press("q");
    const closing = a.sent.filter((s) => s.session === "kid" && (s.name === "closing" || s.name === "child_closed"));
    expect(closing.map((c) => [c.name, c.kind])).toEqual([
      ["closing", "request"],
      ["child_closed", "notify"],
    ]);
    expect(closing[0]?.payload.reason).toBe("quit");
    expect(await a.frame()).not.toContain("Palette");
    expect(a.has("kid")).toBe(false);
    await a.press("j", "j", "return");
    expect(a.events("root").filter((e) => e.action === "select")).toEqual([expect.objectContaining({ row: "beta" })]);
  });

  test("close from Lua ends the overlay the same way", async () => {
    const a = await start();
    await a.send("root", "child_open", { child: "kid", width: 30, height: 8 });
    await a.send("kid", "mount", mount(list("palette", "Palette", ["one"])));
    await a.send("kid", "close", { reason: "select" });
    expect(a.sent.find((s) => s.session === "kid" && s.name === "closing")?.payload.reason).toBe("select");
    expect(a.sent.some((s) => s.session === "kid" && s.name === "child_closed")).toBe(true);
    expect(await a.frame()).not.toContain("Palette");
  });

  test("child_drop takes it away without a word", async () => {
    const a = await start();
    await a.send("root", "child_open", { child: "kid", width: 30, height: 8 });
    await a.send("kid", "mount", mount(list("palette", "Palette", ["one"])));
    await a.send("root", "child_drop", { child: "kid" });
    expect(a.sent.some((s) => s.session === "kid" && (s.name === "closing" || s.name === "child_closed"))).toBe(false);
    expect(await a.frame()).not.toContain("Palette");
    expect(a.has("kid")).toBe(false);
  });

  test("a confirm over the parent answers on its own session", async () => {
    const a = await start();
    await a.send("root", "child_open", { child: "ask", width: 30, height: 6 });
    await a.send(
      "ask",
      "mount",
      mount({
        kind: "confirm",
        id: "c",
        title: "Kill?",
        lines: ["really"],
        choices: [
          { key: "y", label: "yes" },
          { key: "n", label: "no", default: true },
        ],
      }),
    );
    expect(await a.frame()).toContain("Kill?");
    await a.press("y");
    expect(a.events("ask")).toContainEqual(expect.objectContaining({ action: "choice", value: "y" }));
    expect(a.events("root").some((e) => e.action === "choice")).toBe(false);
  });

  test("two stacked windows: only the top one has the keyboard", async () => {
    const a = await start();
    await a.send("root", "child_open", { child: "one", width: 30, height: 8 });
    await a.send("one", "mount", mount(list("first", "First", ["x1", "x2"])));
    await a.send("root", "child_open", { child: "two", width: 30, height: 8 });
    await a.send("two", "mount", mount(list("second", "Second", ["y1", "y2"])));
    await a.press("j", "j", "return");
    expect(a.events("two").filter((e) => e.action === "select")).toHaveLength(1);
    expect(a.events("one").filter((e) => e.action === "select")).toHaveLength(0);
    await a.send("root", "child_drop", { child: "two" });
    await a.press("j", "j", "return");
    expect(a.events("one").filter((e) => e.action === "select")).toHaveLength(1);
  });

  test("a click on the parent behind the stacked window is not for the parent", async () => {
    const a = await start();
    const rowOf = (f: string, text: string) => f.split("\n").findIndex((l) => l.includes(text));
    const y = rowOf(await a.frame(), "beta");
    expect(y).toBeGreaterThan(0);
    await a.send("root", "child_open", { child: "kid", width: 30, height: 8 });
    await a.send("kid", "mount", mount(list("palette", "Palette", ["one", "two"])));
    // the left edge of the parent is still visible beside the overlay
    await act(async () => {
      await a.setup.mockMouse.click(3, y);
    });
    await a.tick();
    expect(a.events("root").filter((e) => e.action === "select")).toEqual([]);
    await a.send("kid", "close", { reason: "select" });
    for (let i = 0; i < 2; i++) {
      await act(async () => {
        await a.setup.mockMouse.click(3, y);
      });
      await a.tick();
    }
    expect(a.events("root").filter((e) => e.action === "select")).toEqual([expect.objectContaining({ row: "beta" })]);
  });

  test("a title patch retitles a window drawn by this process", async () => {
    const a = await start();
    await a.send("root", "child_open", { child: "kid", width: 30, height: 8 });
    await a.send("kid", "mount", mount(list("palette", "Palette", ["one"])));
    await a.send("kid", "patch", { ops: [{ path: "title", value: "Renamed" }] });
    const f = await a.frame();
    expect(f).toContain("Renamed");
    expect(f).not.toContain("Palette");
  });
});

describe("overlayBox", () => {
  const room = { w: 60, h: 20 };
  test("centres the box, border included", () => {
    expect(overlayBox({ w: 30, h: 8 }, 0, room)).toEqual({ w: 32, h: 10, left: 14, top: 5 });
  });
  test("is at least as wide as its legend", () => {
    expect(overlayBox({ w: 20, h: 8 }, 40, room).w).toBe(42);
  });
  test("never bigger than the parent", () => {
    expect(overlayBox({ w: 200, h: 80 }, 300, room)).toEqual({ w: 60, h: 20, left: 0, top: 0 });
  });
});
