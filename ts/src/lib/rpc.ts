// The live channel to Neovim: msgpack-RPC over the socket in $NVIM, which every terminal job
// of Neovim inherits. TS -> Lua is `nvim_exec_lua` calling `require("opentui.rpc").dispatch`
// with one envelope; Lua -> TS is a notification `opentui` carrying one envelope. Outside
// Neovim `noRpc()` stands in: notifications vanish and requests reject, so an app also runs
// standalone. See docs in design/05-rpc-protocol.md.
import { connect, type Socket } from "node:net";
import { decodeMultiStream, encode } from "@msgpack/msgpack";
import { VERSION } from "../version.ts";
import { type Envelope, envelope, PROTOCOL, RPC_METHOD, SESSION_ENV } from "./protocol.ts";

export type Handler = (payload: Record<string, unknown>, env: Envelope) => void;

export interface Rpc {
  /** True when connected to Neovim. */
  readonly live: boolean;
  readonly session: string;
  /** Neovim's channel id for this client, 0 when standalone. */
  readonly chan: number;
  /** Fire and forget. */
  notify(name: string, payload: object): void;
  /** Wait for Lua's answer. Rejects when standalone, on a Lua error, or after `timeoutMs`. */
  request(name: string, payload: object, timeoutMs?: number): Promise<unknown>;
  /** Subscribe to a message from Lua; returns the unsubscribe function. */
  on(name: string, fn: Handler): () => void;
  /** Requests sent and not answered yet: a test waits for 0 instead of sleeping. */
  pending(): number;
  /** Resolves once nothing is pending. */
  idle(): Promise<void>;
  close(): void;
}

/** What to use outside Neovim. */
export function noRpc(session = "standalone"): Rpc {
  return {
    live: false,
    session,
    chan: 0,
    notify() {},
    request: () => Promise.reject(new Error("not running inside Neovim ($NVIM is not set)")),
    on: () => () => {},
    pending: () => 0,
    idle: () => Promise.resolve(),
    close() {},
  };
}

type Msg = unknown[];

/**
 * Connect to a msgpack-RPC server (Neovim's `--listen` socket) and speak the opentui protocol.
 * `onDisconnect` runs once when Neovim goes away (killed, crashed, or it closed the channel), never
 * for our own `close()`: a window process whose editor is gone has nothing left to draw for.
 */
export async function connectRpc(address: string, session: string, timeoutMs = 5000, onDisconnect?: () => void): Promise<Rpc> {
  const sock: Socket = connect(address);
  await new Promise<void>((resolve, reject) => {
    sock.once("connect", () => resolve());
    sock.once("error", reject);
  });
  // a write to a peer that is gone raises EPIPE or ECONNRESET here: the read loop below sees the close
  sock.on("error", () => {});
  let closedByUs = false;
  let nextId = 0;
  const waiting = new Map<number, { resolve: (v: unknown) => void; reject: (e: Error) => void; timer: ReturnType<typeof setTimeout> }>();
  const handlers = new Map<string, Set<Handler>>();
  const idleWaiters: (() => void)[] = [];
  const settle = () => {
    if (waiting.size === 0) for (const w of idleWaiters.splice(0)) w();
  };

  const write = (m: Msg) => {
    if (!sock.destroyed) sock.write(encode(m));
  };
  const call = (method: string, args: unknown[], ms = timeoutMs) =>
    new Promise<unknown>((resolve, reject) => {
      const id = ++nextId;
      const timer = setTimeout(() => {
        waiting.delete(id);
        reject(new Error(`rpc request ${method} timed out after ${ms} ms`));
        settle();
      }, ms);
      waiting.set(id, { resolve, reject, timer });
      write([0, id, method, args]);
    });

  const onMessage = (m: Msg) => {
    if (m[0] === 1) {
      const w = waiting.get(m[1] as number);
      if (!w) return;
      waiting.delete(m[1] as number);
      clearTimeout(w.timer);
      if (m[2]) w.reject(new Error(String((m[2] as unknown[])[1] ?? m[2])));
      else w.resolve(m[3]);
      settle();
    } else if (m[0] === 2 && m[1] === RPC_METHOD) {
      const env = (m[2] as unknown[])[0] as Envelope | undefined;
      if (!env || env.v !== PROTOCOL || env.session !== session) return;
      for (const fn of handlers.get(env.name) ?? []) fn(env.payload as Record<string, unknown>, env);
    } else if (m[0] === 0) {
      // Neovim asked us something: we serve nothing.
      write([1, m[1], [0, `opentui-nvim serves no method "${String(m[2])}"`], null]);
    }
  };
  (async () => {
    async function* chunks() {
      for await (const c of sock) yield c as Uint8Array;
    }
    try {
      for await (const m of decodeMultiStream(chunks())) onMessage(m as Msg);
    } catch {
      /* the socket closed or sent garbage: the app is on its own */
    }
    for (const w of waiting.values()) {
      clearTimeout(w.timer);
      w.reject(new Error("the connection to Neovim closed"));
    }
    waiting.clear();
    settle();
    if (!closedByUs) onDisconnect?.();
  })();

  const info = (await call("nvim_get_api_info", [])) as [number, unknown];
  const chan = info[0];
  await call("nvim_set_client_info", ["opentui-nvim", { major: 0, minor: 1, patch: 0 }, "remote", {}, { session, version: VERSION }]);
  const exec = (name: string, payload: object) => ["return require('opentui.rpc').dispatch(...)", [envelope(session, name, payload)]];
  return {
    live: true,
    session,
    chan,
    notify(name, payload) {
      write([2, "nvim_exec_lua", exec(name, payload)]);
    },
    request(name, payload, ms) {
      return call("nvim_exec_lua", exec(name, payload), ms);
    },
    on(name, fn) {
      const set = handlers.get(name) ?? new Set<Handler>();
      handlers.set(name, set);
      set.add(fn);
      return () => {
        set.delete(fn);
      };
    },
    pending: () => waiting.size,
    idle: () => (waiting.size === 0 ? Promise.resolve() : new Promise<void>((r) => idleWaiters.push(r))),
    close() {
      closedByUs = true;
      sock.destroy();
    },
  };
}

/** The Rpc for this process: connected when $NVIM and $OPENTUI_NVIM_SESSION are set, else standalone. */
export async function openRpc(env: Record<string, string | undefined> = process.env, onDisconnect?: () => void): Promise<Rpc> {
  const addr = env.NVIM;
  const session = env[SESSION_ENV];
  if (!addr || !session) return noRpc(session ?? "standalone");
  return await connectRpc(addr, session, undefined, onDisconnect);
}
