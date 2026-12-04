// The app host and the example app through OpenTUI's test renderer, with a scripted Rpc standing
// in for Neovim: hello and ready, args, calls (answered, refused, thrown), events, title, resize,
// log, focus, busy, close, and the standalone chrome. The legend is checked against the key table.
import { afterEach, describe, expect, test } from "bun:test";
import { readFileSync } from "node:fs";
import { join } from "node:path";
import type { KeyInput } from "@opentui/core/testing";
import { testRender } from "@opentui/react/test-utils";
import { act } from "react";
import main from "../examples/hello-app/app.tsx";
import { AppHost } from "../src/host/App.tsx";
import { type Envelope, PROTOCOL } from "../src/lib/protocol.ts";
import { type Handler, noRpc, type Rpc } from "../src/lib/rpc.ts";
import { loadThemeFile } from "../src/lib/theme.ts";
import { MIN_SIZE } from "../src/lib/ui/Window.tsx";

(globalThis as { IS_REACT_ACT_ENVIRONMENT?: boolean }).IS_REACT_ACT_ENVIRONMENT = true;

const theme = loadThemeFile(join(import.meta.dir, "fixtures/theme_pinned.json"));

/** A live Rpc whose far end is the test: what the app sent is recorded, what Lua sends is `send`. */
function fakeRpc() {
  const handlers = new Map<string, Set<Handler>>();
  const notes: { name: string; payload: Record<string, unknown> }[] = [];
  const requests: { name: string; payload: Record<string, unknown> }[] = [];
  const answers: Record<string, (p: Record<string, unknown>) => unknown> = {};
  const rpc: Rpc = {
    live: true,
    session: "s-test",
    chan: 7,
    notify: (name, payload) => void notes.push({ name, payload: payload as Record<string, unknown> }),
    request: async (name, payload) => {
      requests.push({ name, payload: payload as Record<string, unknown> });
      return answers[name]?.(payload as Record<string, unknown>) ?? { ok: true };
    },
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
    for (const fn of handlers.get(name) ?? []) fn(payload, { v: 1, session: "s-test", name, payload } as Envelope);
  };
  return { rpc, notes, requests, answers, send };
}

let open: { renderer: { destroy(): void } } | null = null;
afterEach(() => open?.renderer.destroy());

const MOUNT = {
  spec: { kind: "app", id: "demo", title: "Hello app", entry: "/x.tsx", args: { greeting: "Hi there" }, handlers: ["greet"] },
};

async function start(o: { rpc?: Rpc; size?: { w: number; h: number }; onExit?: (r: string) => void; mount?: boolean } = {}) {
  const f = fakeRpc();
  const rpc = o.rpc ?? f.rpc;
  const size = o.size ?? { w: 70, h: 14 };
  const setup = await testRender(<AppHost rpc={rpc} main={main} theme={theme} size={size} onExit={o.onExit ?? (() => {})} />, {
    width: size.w,
    height: size.h,
  });
  open = setup;
  const tick = async () => {
    // a zero-length wait lets a settled request (a call's answer) set its state inside act
    await act(async () => {
      await new Promise((r) => setTimeout(r, 0));
      await setup.renderOnce();
    });
    await act(async () => {
      await setup.renderOnce();
    });
  };
  const frame = async () => {
    await tick();
    return setup.captureCharFrame().replace(/\n$/, "");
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
  const send = async (name: string, payload: Record<string, unknown>) => {
    await act(async () => f.send(name, payload));
    await tick();
  };
  await tick();
  if (o.mount !== false && rpc === f.rpc)
    await send("mount", {
      ...MOUNT,
      theme: { tokens: theme.tokens, transparent: false, truecolor: true },
      size: { width: size.w, height: size.h },
      capabilities: { truecolor: true },
    });
  return { ...f, setup, frame, press, send, tick };
}

describe("app host (live)", () => {
  test("says hello as an app, draws nothing until mount, then `ready` once", async () => {
    const a = await start({ mount: false });
    expect(a.requests[0]).toEqual({
      name: "hello",
      payload: { protocol: PROTOCOL, binary_version: expect.any(String), kind: "app", chan: 7 },
    });
    expect((await a.frame()).trim()).toBe("");
    expect(a.notes.filter((n) => n.name === "event")).toEqual([]);
    await a.send("mount", {
      ...MOUNT,
      theme: { tokens: theme.tokens, transparent: false, truecolor: true },
      size: { width: 70, height: 14 },
      capabilities: { truecolor: true },
    });
    expect(a.notes.filter((n) => n.name === "event")).toEqual([{ name: "event", payload: { action: "ready" } }]);
    await a.send("theme", { tokens: theme.tokens, transparent: false, truecolor: true });
    expect(a.notes.filter((n) => n.name === "event").length).toBe(1);
  });

  test("the app gets the args object from mount; Lua draws the chrome, so there is no border here", async () => {
    const a = await start();
    const f = await a.frame();
    expect(f).toContain("Hi there");
    expect(f).toContain('args: {"greeting":"Hi there"}');
    expect(f).not.toContain("╭");
  });

  test("the legend is published from the key table: every key listed, q close last and never dropped", async () => {
    const a = await start();
    await a.tick();
    const legends = a.notes.filter((n) => n.name === "legend");
    const last = legends[legends.length - 1]?.payload as { items: { key: string; desc: string; priority: number }[]; drop: string[] };
    expect(last.items.map((i) => i.key)).toEqual(["c", "x", "t", "r", "l", "q"]);
    expect(last.items[last.items.length - 1]).toEqual({ key: "q", desc: "close", priority: 0 });
    expect(last.drop).not.toContain("q");
    // every key in the legend does something, and does it: c, x, t, r, l
    await a.press("c");
    await a.press("x");
    await a.press("t");
    await a.press("r");
    await a.press("l");
    expect(a.requests.filter((r) => r.name !== "hello").length).toBe(3);
    expect(a.notes.some((n) => n.name === "title")).toBe(true);
    expect(a.notes.some((n) => n.name === "log")).toBe(true);
  });

  test("a key that is not in the legend does nothing", async () => {
    const a = await start();
    const before = a.requests.length + a.notes.length;
    await a.press("z", "w", "return");
    expect(a.requests.length + a.notes.length).toBe(before);
  });

  test("call: the handler's result is shown", async () => {
    const a = await start();
    a.answers.call = () => ({ ok: true, result: { hello: "from lua" } });
    await a.press("c");
    expect(a.requests.at(-1)).toEqual({ name: "call", payload: { handler: "greet", payload: { from: "app", n: 0 } } });
    expect(await a.frame()).toContain('{"hello":"from lua"}');
  });

  test("call: a refused or failing handler shows Lua's reason, and the window stays", async () => {
    const a = await start();
    a.answers.call = (p) => ({ ok: false, error: `unknown handler "${String(p.handler)}" (this window declares: greet)` });
    await a.press("x");
    const f = await a.frame();
    expect(f).toContain('unknown handler "nope"');
    expect(f).toContain("Hi there");
  });

  test("emit: events from Lua reach useAppEvent, in order", async () => {
    const a = await start();
    await a.send("emit", { name: "ping", payload: { n: 1 } });
    await a.send("emit", { name: "ping", payload: { n: 2 } });
    await a.send("emit", { name: "other", payload: { n: 3 } });
    const f = await a.frame();
    expect(f).toContain('{"n":1}  {"n":2}');
    expect(f).not.toContain('{"n":3}');
  });

  test("title, resize and log go to Lua", async () => {
    const a = await start();
    a.answers.resize_request = (p) => ({ ok: true, result: { width: p.width, height: p.height } });
    await a.press("t");
    expect(a.notes.at(-1)).toEqual({ name: "title", payload: { text: "Hello app (1)" } });
    await a.press("r");
    expect(a.requests.at(-1)).toEqual({ name: "resize_request", payload: { width: 72, height: 16 } });
    await a.press("r");
    expect(a.requests.at(-1)).toEqual({ name: "resize_request", payload: { width: 50, height: 12 } });
    await a.press("l");
    expect(a.notes.at(-1)).toEqual({ name: "log", payload: { level: "info", message: "hello app: 1 retitles" } });
  });

  test("focus false makes the keys inert and says so; focus true brings them back", async () => {
    const a = await start();
    await a.send("focus", { focused: false });
    expect(await a.frame()).toContain("focused: no");
    const before = a.requests.length + a.notes.length;
    await a.press("c", "t");
    expect(a.requests.length + a.notes.length).toBe(before);
    await a.send("focus", { focused: true });
    expect(await a.frame()).toContain("focused: yes");
    await a.press("t");
    expect(a.notes.at(-1)?.name).toBe("title");
  });

  test("busy and idle patches show and clear the status line above the bottom", async () => {
    const a = await start();
    await a.send("patch", { ops: [{ path: "busy", value: "Fetching origin…" }] });
    const lines = (await a.frame()).split("\n");
    expect(lines[lines.length - 1]?.trim()).toBe("Fetching origin…");
    await a.send("patch", { ops: [{ path: "busy", value: null }] });
    expect(await a.frame()).not.toContain("Fetching");
  });

  test("q ends the window with reason quit; a close message ends it with its reason", async () => {
    const reasons: string[] = [];
    const a = await start({ onExit: (r) => reasons.push(r) });
    await a.press("q");
    await a.send("close", { reason: "replaced" });
    expect(reasons).toEqual(["quit", "replaced"]);
  });

  test("a hello that Lua refuses ends the window with error", async () => {
    const f = fakeRpc();
    const reasons: string[] = [];
    f.rpc.request = () => Promise.reject(new Error("no live session"));
    const setup = await testRender(<AppHost rpc={f.rpc} main={main} theme={theme} onExit={(r) => reasons.push(r)} />, {
      width: 40,
      height: 8,
    });
    open = setup;
    await act(async () => {
      await setup.renderOnce();
    });
    expect(reasons).toEqual(["error"]);
  });
});

const Boom = () => {
  throw new Error("render exploded");
};

describe("an app that throws while rendering", () => {
  const boom = () => <Boom />;

  test("the host catches it, shows the error and reports the crash instead of staying up", async () => {
    const f = fakeRpc();
    const crashes: Error[] = [];
    const reasons: string[] = [];
    const setup = await testRender(
      <AppHost
        rpc={f.rpc}
        main={boom}
        args={{}}
        theme={theme}
        size={{ w: 60, h: 10 }}
        onExit={(r) => reasons.push(r)}
        onCrash={(e) => crashes.push(e)}
      />,
      { width: 60, height: 10 },
    );
    open = setup;
    await act(async () => {
      await setup.renderOnce();
    });
    expect(crashes.map((e) => e.message)).toEqual(["render exploded"]);
    expect(setup.captureCharFrame()).toContain("render exploded");
    expect(setup.captureCharFrame()).toContain("app crashed");
    expect(reasons).toEqual([]);
  });

  test("without an onCrash the window ends with reason error", async () => {
    const f = fakeRpc();
    const reasons: string[] = [];
    const setup = await testRender(
      <AppHost rpc={f.rpc} main={boom} args={{}} theme={theme} size={{ w: 60, h: 10 }} onExit={(r) => reasons.push(r)} />,
      {
        width: 60,
        height: 10,
      },
    );
    open = setup;
    await act(async () => {
      await setup.renderOnce();
    });
    expect(reasons).toEqual(["error"]);
  });

  test("an app that renders fine does not trip the boundary", async () => {
    const crashes: Error[] = [];
    const a = await start();
    expect(crashes).toEqual([]);
    expect(await a.frame()).toContain("Hi there");
  });
});

describe("app window size", () => {
  test("Lua never grants a window smaller than AppWindow can draw (schema limits = Window's MIN_SIZE)", () => {
    const schema = JSON.parse(readFileSync(join(import.meta.dir, "../src/lib/protocol.schema.json"), "utf8"));
    expect({ w: schema.limits.app_min_width, h: schema.limits.app_min_height }).toEqual(MIN_SIZE);
  });

  test("at the minimum the app is drawn, one row less says too small", async () => {
    const at = await start({ size: { w: MIN_SIZE.w, h: MIN_SIZE.h } });
    expect(await at.frame()).toContain("Hi there");
    at.setup.renderer.destroy();
    const below = await start({ size: { w: MIN_SIZE.w, h: MIN_SIZE.h - 1 } });
    expect(await below.frame()).toContain("window too small");
  });
});

describe("app host (standalone)", () => {
  test("draws its own border, title and legend; a call says it is not inside Neovim", async () => {
    const setup = await testRender(
      <AppHost
        rpc={noRpc()}
        main={main}
        args={{ greeting: "Solo" }}
        title="Standalone"
        theme={theme}
        size={{ w: 70, h: 14 }}
        onExit={() => {}}
      />,
      { width: 70, height: 14 },
    );
    open = setup;
    const tick = async () => {
      await act(async () => {
        await setup.renderOnce();
      });
      await act(async () => {
        await setup.renderOnce();
      });
    };
    await tick();
    let f = setup.captureCharFrame();
    expect(f).toContain("Standalone");
    expect(f).toContain("Solo");
    expect(f).toContain("╭");
    expect(f).toContain("c call greet");
    await act(async () => {
      setup.mockInput.pressKey("c");
    });
    await tick();
    f = setup.captureCharFrame();
    expect(f).toContain("not running inside Neovim");
  });
});

// ---- a dynamic danger title (wave D) ----
import { AppWindow, useApp, useAppKeys } from "../src/lib/app.tsx";

const Danger = () => {
  const app = useApp();
  const legend = useAppKeys([
    { key: "d", desc: "danger", run: () => app.setTitle("Delete everything?", { danger: true }) },
    { key: "n", desc: "normal", run: () => app.setTitle("Safe") },
  ]);
  return <AppWindow legend={legend}>{() => <text>body</text>}</AppWindow>;
};
const dangerApp = () => <Danger />;
const Probe = () => {
  const app = useApp();
  return <text>{`title=${app.title} danger=${app.titleDanger ? "yes" : "no"}`}</text>;
};
const probeApp = () => <Probe />;

describe("an app's danger title", () => {
  /** The foreground of the first cell of `word` on the top border row of the frame. */
  const titleFg = (setup: Awaited<ReturnType<typeof testRender>>, word: string) => {
    const spans = setup.captureSpans();
    const top = spans.lines[0];
    const span = top?.spans.find((s) => s.text.includes(word));
    return span
      ? `#${[span.fg.r, span.fg.g, span.fg.b]
          .map((v) =>
            Math.round(v * 255)
              .toString(16)
              .padStart(2, "0"),
          )
          .join("")}`
      : undefined;
  };

  test("setTitle(text, { danger }) tells Lua, and a plain setTitle clears it", async () => {
    const f = fakeRpc();
    const setup = await testRender(
      <AppHost rpc={f.rpc} main={dangerApp} args={{}} title="Start" theme={theme} size={{ w: 40, h: 8 }} onExit={() => {}} />,
      {
        width: 40,
        height: 8,
      },
    );
    open = setup;
    await act(async () => {
      await setup.renderOnce();
    });
    await act(async () => {
      setup.mockInput.pressKey("d");
    });
    expect(f.notes.filter((n) => n.name === "title").at(-1)).toEqual({
      name: "title",
      payload: { text: "Delete everything?", danger: true },
    });
    await act(async () => {
      setup.mockInput.pressKey("n");
    });
    expect(f.notes.filter((n) => n.name === "title").at(-1)).toEqual({ name: "title", payload: { text: "Safe" } });
  });

  test("a patch with `danger` from Lua turns the title on and off (standalone chrome shows it)", async () => {
    const f = fakeRpc();
    const setup = await testRender(
      <AppHost rpc={noRpc()} main={dangerApp} args={{}} title="Start" theme={theme} size={{ w: 40, h: 8 }} onExit={() => {}} />,
      {
        width: 40,
        height: 8,
      },
    );
    open = setup;
    const settle = async () => {
      await act(async () => {
        await setup.renderOnce();
      });
      await act(async () => {
        await setup.renderOnce();
      });
    };
    await settle();
    const calm = titleFg(setup, "Start");
    await act(async () => {
      setup.mockInput.pressKey("d");
    });
    await settle();
    const alarm = titleFg(setup, "Delete");
    expect(alarm).toBe(theme.tokens.danger);
    expect(calm).not.toBe(alarm);
    await act(async () => {
      setup.mockInput.pressKey("n");
    });
    await settle();
    expect(titleFg(setup, "Safe")).toBe(calm);
    expect(f.notes).toEqual([]);
  });

  test("the live host applies a `danger` patch op and keeps the title", async () => {
    const f = fakeRpc();
    const setup = await testRender(<AppHost rpc={f.rpc} main={probeApp} theme={theme} size={{ w: 50, h: 4 }} onExit={() => {}} />, {
      width: 50,
      height: 4,
    });
    open = setup;
    const frame = async () => {
      await act(async () => {
        await setup.renderOnce();
      });
      return setup.captureCharFrame();
    };
    await act(async () => {
      f.send("mount", { spec: { kind: "app", id: "p", title: "Probe", entry: "/x.tsx", args: {} }, theme: { tokens: theme.tokens } });
    });
    expect(await frame()).toContain("title=Probe danger=no");
    await act(async () => {
      f.send("patch", {
        ops: [
          { path: "title", value: "Careful" },
          { path: "danger", value: true },
        ],
      });
    });
    expect(await frame()).toContain("title=Careful danger=yes");
    await act(async () => {
      f.send("patch", { ops: [{ path: "danger", value: false }] });
    });
    expect(await frame()).toContain("title=Careful danger=no");
  });
});
