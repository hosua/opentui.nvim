// The RPC message catalogue shared by the host and every app. `protocol.schema.json` is the
// source of truth; these types mirror it and test/protocol.test.ts checks the fixtures against
// the schema, so a drift on either side (here or in lua/opentui/rpc.lua) fails a test.
export const PROTOCOL = 1;
export const SESSION_ENV = "OPENTUI_NVIM_SESSION";
export const RPC_METHOD = "opentui";

/** Names the TUI sends to Lua (the only ones `opentui.rpc.dispatch` accepts). */
export const TUI_TO_LUA = ["hello", "event", "legend", "closing", "title", "call", "resize_request", "log", "child_closed"] as const;
/** Names Lua sends to the TUI. */
export const LUA_TO_TUI = ["mount", "theme", "patch", "close", "emit", "focus", "child_open", "child_drop"] as const;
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
  /** What this binary can do beyond protocol 1: `"child"` draws windows Lua stacks on this one (`child_open`). */
  features?: string[];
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
/** `title`: an app changes the float's title. */
export interface TitlePayload {
  text: string;
  /** Draw the title in the danger colour (a destructive screen); absent = the normal title. */
  danger?: boolean;
}
/** `call`: an app calls one of the handlers its `ui.app` declared. A request; Lua answers `CallResult`. */
export interface CallPayload {
  handler: string;
  payload?: unknown;
}
/** What `opentui.rpc.dispatch` returns for a `call`: the handler's result, or why it did not run. */
export type CallResult = { ok: true; result?: unknown } | { ok: false; error: string };
/** `resize_request`: ask Lua to resize the float. A request; Lua answers with the size it granted. */
export interface ResizeRequestPayload {
  width: number;
  height: number;
}
export type ResizeResult = { ok: true; result: { width: number; height: number } } | { ok: false; error: string };
export const LOG_LEVELS = ["debug", "info", "warn", "error"] as const;
export type LogLevel = (typeof LOG_LEVELS)[number];
/** `log`: a line for the log file and `:OpenTUI log`. */
export interface LogPayload {
  level: LogLevel;
  message: string;
}
/** `emit`: Lua sends a named event to an app (`h:emit(name, payload)`). */
export interface EmitPayload {
  name: string;
  payload?: unknown;
}
/** `focus`: the window gained or lost the keyboard (a dialog opened on top of it). */
export interface FocusPayload {
  focused: boolean;
}
/** `child_open` (to the parent's session): draw the window `child` (its own session) over this one, `width` x `height` inner cells. */
export interface ChildOpenPayload {
  child: string;
  width: number;
  height: number;
}
/** `child_drop` (to the parent's session): Lua closed `child` without waiting; take it off the screen. */
export interface ChildDropPayload {
  child: string;
}
/** `child_closed` (from the child's session): the stacked window ended; Lua tears its session down. */
export interface ChildClosedPayload {
  reason: string;
}
export interface MountPayload {
  spec: Record<string, unknown>;
  theme: ThemeMessage;
  size: { width: number; height: number };
  capabilities: { truecolor: boolean };
  /** `setup({ legend })`: how the legend is drawn (see `LegendStyle`). Absent: the default. */
  legend?: { position?: "bottom" | "top" | "none"; separator?: string; icons?: boolean };
  /**
   * The resolved settings (05-rpc-protocol.md): `legend` as above and `rules`, the eight toggles
   * (`legend_position` is a value). The TUI never reads the settings file; Lua resolves it.
   */
  settings?: { legend?: MountPayload["legend"]; rules?: Record<string, boolean | string> };
  /** `setup({ icons })`: the glyph in front of a level's title (`warn`, `danger`, `info`, `ok`). */
  icons?: Record<string, string>;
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
