// The RPC message catalogue shared by the host and every app. `protocol.schema.json` is the
// source of truth; these types mirror it and test/protocol.test.ts checks the fixtures against
// the schema, so a drift on either side (here or in lua/opentui/rpc.lua) fails a test.
export const PROTOCOL = 1;
export const SESSION_ENV = "OPENTUI_NVIM_SESSION";
export const RPC_METHOD = "opentui";

/** Names the TUI sends to Lua (the only ones `opentui.rpc.dispatch` accepts). */
export const TUI_TO_LUA = ["hello", "event", "legend", "closing"] as const;
/** Names Lua sends to the TUI. */
export const LUA_TO_TUI = ["mount", "theme", "patch", "close"] as const;
export type TuiToLua = (typeof TUI_TO_LUA)[number];
export type LuaToTui = (typeof LUA_TO_TUI)[number];

export interface Envelope<N extends string = string, P = unknown> {
  v: 1;
  session: string;
  name: N;
  payload: P;
}

export interface HelloPayload {
  protocol: number;
  binary_version: string;
  kind: string;
  /** Neovim's channel id for this client (from nvim_get_api_info), so Lua can rpcnotify back. */
  chan: number;
}
export interface EventPayload {
  action: string;
  row?: string;
  section?: string;
  marked?: string[];
  query?: string;
  value?: unknown;
  /** The tab the event came from, in a tabs window. */
  tab?: string;
}
export interface LegendEntry {
  key: string;
  desc: string;
  priority?: number;
}
export interface LegendPayload {
  items: LegendEntry[];
  /** Keys (as in `items`) in the order they go when the window is too narrow, first to go first. */
  drop?: string[];
}
export interface ClosingPayload {
  reason: string;
  result?: unknown;
}
export interface MountPayload {
  spec: Record<string, unknown>;
  theme: ThemeMessage;
  size: { width: number; height: number };
  capabilities: { truecolor: boolean };
}
export interface ThemeMessage {
  tokens: Record<string, string>;
  transparent: boolean;
  truecolor: boolean;
  /** The contrast the Lua guard enforces; the selection band applies it to meaning colours. Default 4.5. */
  min_contrast?: number;
}
export interface PatchOp {
  path: string;
  value: unknown;
}
export interface PatchPayload {
  ops: PatchOp[];
}
export interface ClosePayload {
  reason: string;
}

export const envelope = <N extends string, P>(session: string, name: N, payload: P): Envelope<N, P> => ({ v: 1, session, name, payload });
