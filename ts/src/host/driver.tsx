// The deterministic driver: `opentui-nvim host --script=keys.json --frames=dir --spec=spec.json`.
// Runs the host without Neovim in OpenTUI's test renderer, applies the scripted steps and writes
// one character frame per `frame` step, then the effects the window asked for (what Lua would
// have received) to effects.json. No terminal, no sleeps: `wait: "idle"` renders until quiet.
//
// Script: [{ "key": "j" }, { "keys": ["j", "j"] }, { "wait": "idle" }, { "resize": [60, 20] }, { "frame": "after-move" }]
// A `patch` step plays the part of Lua answering: `{ "patch": [{ "path": "preview", "value": ... }] }` reaches the
// window as a `patch` message (the API docs use it to show a preview pane or a lazy node that Lua filled).
// An `emit` step plays `h:emit(name, payload)`: `{ "emit": "files", "payload": { "count": 3 } }` reaches an app's
// `useAppEvent("files", ...)`, so an app test needs no hidden key of its own to fire an event.
import { mkdirSync, writeFileSync } from "node:fs";
import { join } from "node:path";
import type { ReactNode } from "react";
import type { PatchOp } from "../lib/protocol.ts";
import { type Handler, noRpc, type Rpc } from "../lib/rpc.ts";
import type { Theme } from "../lib/theme.ts";
import type { AnyEffect } from "../lib/ui/common.ts";
import { type AnySpec, HostApp } from "./Host.tsx";

export type Step =
  | { key: string }
  | { keys: string[] }
  | { wait: "idle" }
  | { resize: [number, number] }
  | { frame: string }
  | { click: [number, number] }
  | { patch: PatchOp[] }
  | { emit: string; payload?: unknown };

export interface DriverOptions {
  /** A window spec to draw with the generic host. */
  spec?: AnySpec;
  /** Or any element (an app's host): given the function that records how the window ended, and the Rpc the script's `patch` and `emit` steps write to. */
  node?: (onExit: (reason: string) => void, rpc: Rpc) => ReactNode;
  script: Step[];
  framesDir: string;
  theme: Theme;
  size: { w: number; h: number };
}

/** How long the input parser holds a lone ESC before it reports it (measured: it is flushed within this). */
const ESCAPE_FLUSH_MS = 40;

type Named =
  | "RETURN"
  | "ESCAPE"
  | "TAB"
  | "BACKSPACE"
  | "ARROW_UP"
  | "ARROW_DOWN"
  | "ARROW_LEFT"
  | "ARROW_RIGHT"
  | "HOME"
  | "END"
  | "DELETE";
const NAMED: Record<string, Named> = {
  return: "RETURN",
  escape: "ESCAPE",
  tab: "TAB",
  backspace: "BACKSPACE",
  up: "ARROW_UP",
  down: "ARROW_DOWN",
  left: "ARROW_LEFT",
  right: "ARROW_RIGHT",
  home: "HOME",
  end: "END",
  delete: "DELETE",
};

export async function runScript(o: DriverOptions): Promise<{ frames: string[]; effects: AnyEffect[] }> {
  const { testRender } = await import("@opentui/react/test-utils");
  mkdirSync(o.framesDir, { recursive: true });
  const effects: AnyEffect[] = [];
  let exited: string | null = null;
  // The host listens for Lua's messages on this; a `patch` step sends one.
  const handlers = new Map<string, Set<Handler>>();
  const rpc: Rpc = {
    ...noRpc(),
    on(name, fn) {
      const set = handlers.get(name) ?? new Set<Handler>();
      handlers.set(name, set);
      set.add(fn);
      return () => void set.delete(fn);
    },
  };
  /** What Lua would send: the window's listeners for `name` hear `payload`. */
  const deliver = (name: string, payload: Record<string, unknown>) => {
    for (const fn of handlers.get(name) ?? []) fn(payload, { v: 1, session: "driver", name, payload });
  };
  const node =
    o.node?.((r) => (exited = r), rpc) ??
    (o.spec ? (
      <HostApp rpc={rpc} spec={o.spec} theme={o.theme} debounce={0} observe={(e) => effects.push(e)} onExit={(r) => (exited = r)} />
    ) : null);
  if (!node) throw new Error("runScript needs a spec or a node");
  const setup = await testRender(node, { width: o.size.w, height: o.size.h });
  // testRender switches React into act() mode; this driver has no act, it renders until quiet.
  (globalThis as { IS_REACT_ACT_ENVIRONMENT?: boolean }).IS_REACT_ACT_ENVIRONMENT = false;
  const passes = async (n = 3) => {
    for (let i = 0; i < n; i++) {
      // Yield once, so a zero-length debounce (a preview request) has fired before the frame.
      await new Promise((r) => setTimeout(r, 0));
      await setup.renderOnce();
    }
  };
  const press = async (key: string) => {
    {
      const mods: { ctrl?: boolean; shift?: boolean } = {};
      let k = key;
      if (k.startsWith("C-")) {
        mods.ctrl = true;
        k = k.slice(2);
      } else if (k.startsWith("S-")) {
        mods.shift = true;
        k = k.slice(2);
      }
      if (k === "space") k = " ";
      if (k === "escape") {
        setup.mockInput.pressEscape();
        // The input parser holds a lone ESC back until it knows no escape sequence follows.
        await Bun.sleep(ESCAPE_FLUSH_MS);
      } else setup.mockInput.pressKey(NAMED[k] ?? k, mods);
    }
    await passes();
  };
  const frames: string[] = [];
  try {
    await passes();
    for (const step of o.script) {
      if (exited) break;
      if ("key" in step) await press(step.key);
      else if ("keys" in step) for (const k of step.keys) await press(k);
      else if ("wait" in step) await passes(4);
      else if ("resize" in step) {
        setup.resize(step.resize[0], step.resize[1]);
        await passes();
      } else if ("patch" in step) {
        deliver("patch", { ops: step.patch });
        await passes();
      } else if ("emit" in step) {
        deliver("emit", { name: step.emit, payload: step.payload ?? null });
        await passes();
      } else if ("click" in step) {
        await setup.mockMouse.click(step.click[0], step.click[1]);
        await passes();
      } else if ("frame" in step) {
        await passes(1);
        const text = setup.captureCharFrame().replace(/\n$/, "");
        frames.push(step.frame);
        writeFileSync(join(o.framesDir, `${step.frame}.txt`), `${text}\n`);
      } else throw new Error(`unknown script step: ${JSON.stringify(step)}`);
    }
    writeFileSync(join(o.framesDir, "effects.json"), `${JSON.stringify({ exited, effects }, null, 1)}\n`);
  } finally {
    setup.renderer.destroy();
  }
  return { frames, effects };
}
