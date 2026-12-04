// What a plugin app (`ui.app{ entry = "…/app.tsx" }`) uses to talk to Neovim: `useApp()` for the
// args Lua passed, the handlers it declared (`call`), its events (`useAppEvent`), the title, the
// size and the log; `AppWindow` for the window chrome, the legend and the busy line; `useAppKeys`
// to bind a key table and publish the matching legend. The host (`opentui-nvim app <entry>`)
// supplies the context; outside Neovim `call` rejects and `AppWindow` draws its own border, so an
// app also runs in a plain terminal. See design/05-rpc-protocol.md.
import { useKeyboard } from "@opentui/react";
import { createContext, type ReactNode, useCallback, useContext, useEffect, useMemo, useRef } from "react";
import { keyName } from "./keys.ts";
import type { PriorityItem } from "./legend.ts";
import type { LogLevel } from "./protocol.ts";
import { fit, type Row } from "./rows.ts";
import type { Rpc } from "./rpc.ts";
import type { Theme } from "./theme.ts";
import { Window } from "./ui/Window.tsx";
import { Line } from "./ui.tsx";

/** A function an app exports: it gets the `args` object of `ui.app` and returns the screen. */
export type AppMain<A = Record<string, unknown>> = (args: A) => ReactNode;

export type AppEventHandler = (payload: unknown) => void;

/** The in-process bus the host feeds with `emit` messages. */
export interface AppBus {
  on(name: string, fn: AppEventHandler): () => void;
  fire(name: string, payload: unknown): void;
}

export function makeBus(): AppBus {
  const subs = new Map<string, Set<AppEventHandler>>();
  return {
    on(name, fn) {
      const set = subs.get(name) ?? new Set<AppEventHandler>();
      subs.set(name, set);
      set.add(fn);
      return () => {
        set.delete(fn);
      };
    },
    fire(name, payload) {
      for (const fn of [...(subs.get(name) ?? [])]) fn(payload);
    },
  };
}

export interface AppContextValue {
  /** The `args` object from `ui.app{ args }` (`{}` when none). */
  args: Record<string, unknown>;
  rpc: Rpc;
  theme: Theme;
  /** The terminal size. */
  size: { w: number; h: number };
  /** False while a dialog or another window has the keyboard (Neovim sent `focus`). */
  focused: boolean;
  /** The title shown in the float's top border. */
  title: string;
  /** The title is drawn in the danger colour (a destructive screen). */
  titleDanger?: boolean;
  /** The loading line Lua set with `h:busy(text)`, if any. */
  busy?: string;
  bus: AppBus;
  /** Call a handler Lua declared. Rejects with Lua's reason when it is unknown or throws. */
  call(handler: string, payload?: unknown, timeoutMs?: number): Promise<unknown>;
  /** Change the float's title; `danger` draws it in the danger colour until the next call. */
  setTitle(text: string, opts?: { danger?: boolean }): void;
  /** Ask for another inner size; resolves to the size Lua granted (clamped to the screen). */
  resize(width: number, height: number): Promise<{ width: number; height: number }>;
  /** A line for the log file and `:OpenTUI log`. */
  log(level: LogLevel, message: string): void;
  /** End the window; `reason` reaches `on_close` ("quit" by default). */
  close(reason?: string): void;
}

const Ctx = createContext<AppContextValue | null>(null);
export const AppProvider = Ctx.Provider;

/** The app's context. Throws outside an app host. */
export function useApp(): AppContextValue {
  const v = useContext(Ctx);
  if (!v) throw new Error("useApp() must run inside an app loaded by `opentui-nvim app` (ui.app)");
  return v;
}

/** The app's context, or null outside an app host (a widget that may run both ways). */
export function useOptionalApp(): AppContextValue | null {
  return useContext(Ctx);
}

/** Hear the event Lua sends with `h:emit(name, payload)`. The latest `fn` is always the one called. */
export function useAppEvent<T = unknown>(name: string, fn: (payload: T) => void): void {
  const { bus } = useApp();
  const ref = useRef(fn);
  ref.current = fn;
  useEffect(() => bus.on(name, (p) => ref.current(p as T)), [bus, name]);
}

export interface AppKey {
  /** A key name as `keyName` produces it: `j`, `space`, `return`, `C-d`, `escape`. */
  key: string;
  desc: string;
  run: () => void;
  /** Higher drops first when the window is narrow. Default 1. */
  priority?: number;
  /** Bound but not in the legend. Use for aliases only: "every key that does something is in the legend". */
  hidden?: boolean;
}

/**
 * Bind a key table and get its legend. The legend is generated from the same table that binds
 * the keys, so the two cannot drift. `q` closes the window and never drops; with `esc` it is
 * `q/Esc`. Keys are inert while the window is not focused.
 */
export function useAppKeys(keys: readonly AppKey[], o: { esc?: boolean } = {}): PriorityItem[] {
  const app = useApp();
  const table = useRef(keys);
  table.current = keys;
  const esc = o.esc === true;
  useKeyboard((e) => {
    if (!app.focused) return;
    const k = keyName(e);
    if (!k) return;
    if (k === "q" || (esc && k === "escape")) return app.close("quit");
    table.current.find((x) => x.key === k)?.run();
  });
  return useMemo(
    () => [
      ...keys.filter((x) => !x.hidden).map((x) => ({ key: x.key, desc: x.desc, priority: x.priority ?? 1 })),
      { key: esc ? "q/Esc" : "q", desc: "close", priority: 0 },
    ],
    [keys, esc],
  );
}

export interface AppWindowProps {
  /** The legend of the current mode (`useAppKeys` returns it). */
  legend: readonly PriorityItem[];
  /** The smallest size worth drawing. Default 28x6. */
  min?: { w: number; h: number };
  children: (inner: { w: number; h: number }) => ReactNode;
}

/**
 * The window around an app's body: theme, legend publishing, the too-small screen, its own
 * border outside Neovim, and the busy line Lua sets. `children` gets the inner size.
 */
export function AppWindow(p: AppWindowProps) {
  const a = useApp();
  return (
    <Window title={a.title} danger={a.titleDanger} theme={a.theme} size={a.size} rpc={a.rpc} legend={p.legend} min={p.min}>
      {(inner) => {
        if (a.busy === undefined) return p.children(inner);
        const room = { w: inner.w, h: Math.max(1, inner.h - 1) };
        const bg = a.theme.transparent ? undefined : a.theme.tokens.bg;
        const status: Row = fit([{ t: `  ${a.busy}`, fg: a.theme.tokens.desc }], inner.w, bg);
        return (
          <>
            <box width={inner.w} height={room.h} flexShrink={0} flexDirection="column">
              {p.children(room)}
            </box>
            <Line row={status} tc={a.theme.truecolor} />
          </>
        );
      }}
    </Window>
  );
}

/** Stable helpers for a context built from an Rpc (used by the host). */
export function useRpcHelpers(rpc: Rpc, setTitle: (t: string, danger: boolean) => void, close: (r?: string) => void) {
  const call = useCallback(
    async (handler: string, payload?: unknown, timeoutMs?: number) => {
      const r = (await rpc.request("call", { handler, payload }, timeoutMs)) as { ok?: boolean; result?: unknown; error?: string } | null;
      if (r?.ok !== true) throw new Error(r?.error ?? `call ${handler} failed`);
      return r.result;
    },
    [rpc],
  );
  const resize = useCallback(
    async (width: number, height: number) => {
      const r = (await rpc.request("resize_request", { width, height })) as {
        ok?: boolean;
        result?: { width: number; height: number };
        error?: string;
      } | null;
      if (r?.ok !== true || !r.result) throw new Error(r?.error ?? "resize_request failed");
      return r.result;
    },
    [rpc],
  );
  const log = useCallback((level: LogLevel, message: string) => rpc.notify("log", { level, message }), [rpc]);
  const title = useCallback(
    (text: string, opts?: { danger?: boolean }) => {
      const danger = opts?.danger === true;
      setTitle(text, danger);
      rpc.notify("title", danger ? { text, danger } : { text });
    },
    [rpc, setTitle],
  );
  return useMemo(() => ({ call, resize, log, setTitle: title, close }), [call, resize, log, title, close]);
}
