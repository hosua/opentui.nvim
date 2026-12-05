// The host of a plugin app (`opentui-nvim app <entry>`): it connects to Neovim, says hello, waits
// for `mount` (the args, the theme), renders the app's exported function inside the app context,
// and turns the other messages into what the app sees: `emit` into events, `focus` into
// `useApp().focused`, `patch` of `busy` into `useApp().busy`, `theme` into new tokens.
import { useKeyboard, useTerminalDimensions } from "@opentui/react";
import { Component, createElement, type ReactNode, useCallback, useEffect, useMemo, useRef, useState } from "react";
import { type AppContextValue, type AppMain, AppProvider, makeBus, useRpcHelpers } from "../lib/app.tsx";
import { fromNvimKey, keyName } from "../lib/keys.ts";
import { type PatchPayload, PROTOCOL } from "../lib/protocol.ts";
import type { Rpc } from "../lib/rpc.ts";
import { DEFAULT_THEME, type Theme, ThemeProvider, themeFromMessage } from "../lib/theme.ts";
import { VERSION } from "../version.ts";

export interface AppHostProps {
  rpc: Rpc;
  /** The app's exported function. */
  main: AppMain;
  /** Args to start with (standalone, tests). Live hosts wait for `mount`. */
  args?: Record<string, unknown>;
  title?: string;
  theme?: Theme;
  /** The window ends: reason is what `closing` carries. */
  onExit: (reason: string) => void;
  /**
   * The app threw while rendering. The window shows the error; the host should then end the process
   * with a non-zero code so Lua tears the window down (`runApp` does). Without it the window ends
   * with reason "error".
   */
  onCrash?: (error: Error) => void;
  /** Overrides the terminal size (tests pin it). */
  size?: { w: number; h: number };
}

/** Calls the app's function as part of a render, so its hooks belong to this component. */
function Body({ main, args }: { main: AppMain; args: Record<string, unknown> }): ReactNode {
  return main(args);
}

/** Catches what the app's own components throw while rendering and shows it. */
class Boundary extends Component<{ onError: (e: Error) => void; fg: string; children?: ReactNode }, { error: Error | null }> {
  state = { error: null as Error | null };
  static getDerivedStateFromError(error: unknown) {
    return { error: error instanceof Error ? error : new Error(String(error)) };
  }
  componentDidCatch(error: unknown) {
    this.props.onError(error instanceof Error ? error : new Error(String(error)));
  }
  render() {
    if (!this.state.error) return this.props.children;
    return (
      <box flexDirection="column">
        <text fg={this.props.fg}>{"app crashed:"}</text>
        <text fg={this.props.fg}>{this.state.error.message}</text>
      </box>
    );
  }
}

export function AppHost(p: AppHostProps) {
  const dims = useTerminalDimensions();
  const w = p.size?.w ?? dims.width;
  const h = p.size?.h ?? dims.height;
  const size = useMemo(() => ({ w, h }), [w, h]);
  const rpc = p.rpc;
  const [args, setArgs] = useState<Record<string, unknown> | null>(p.args ?? null);
  const [title, setTitleText] = useState(p.title ?? "");
  const [titleDanger, setTitleDanger] = useState(false);
  const setTitle = useCallback((text: string, danger = false) => {
    setTitleText(text);
    setTitleDanger(danger);
  }, []);
  const [theme, setTheme] = useState<Theme>(p.theme ?? DEFAULT_THEME);
  const [focused, setFocused] = useState(true);
  // the spec's `keys` table: a press goes to Lua as `{ action: "key" }`; the legend entries are added there
  const specKeys = useRef<{ key: string; action: string }[]>([]);
  const [busy, setBusy] = useState<string | undefined>(undefined);
  const bus = useMemo(() => makeBus(), []);
  const exit = useRef(p.onExit);
  exit.current = p.onExit;
  const crash = useRef(p.onCrash);
  crash.current = p.onCrash;
  const onError = useRef((e: Error) => (crash.current ? crash.current(e) : exit.current("error"))).current;
  const close = useRef((reason?: string) => exit.current(reason ?? "quit")).current;

  useEffect(() => {
    const off = [
      rpc.on("mount", (m) => {
        const spec = m.spec as { kind?: string; title?: string; args?: Record<string, unknown> } | undefined;
        if (spec?.kind !== "app") return;
        setTheme(themeFromMessage(m.theme as never));
        setTitle(spec.title ?? "");
        specKeys.current = Array.isArray((spec as { keys?: unknown }).keys)
          ? (spec as { keys: { key: string; action: string }[] }).keys
          : [];
        setArgs(spec.args && !Array.isArray(spec.args) ? spec.args : {});
      }),
      rpc.on("theme", (m) => setTheme(themeFromMessage(m as never))),
      rpc.on("emit", (m) => bus.fire(String(m.name), m.payload ?? null)),
      rpc.on("focus", (m) => setFocused(m.focused === true)),
      rpc.on("patch", (m) => {
        for (const op of (m as unknown as PatchPayload).ops) {
          if (op.path === "busy") setBusy(typeof op.value === "string" && op.value !== "" ? op.value : undefined);
          else if (op.path === "title" && typeof op.value === "string") setTitleText(op.value);
          else if (op.path === "danger") setTitleDanger(op.value === true);
        }
      }),
      rpc.on("close", (m) => exit.current(String(m.reason ?? "close"))),
    ];
    if (rpc.live)
      rpc.request("hello", { protocol: PROTOCOL, binary_version: VERSION, kind: "app", chan: rpc.chan }).catch(() => exit.current("error"));
    return () => {
      for (const f of off) f();
    };
  }, [rpc, bus, setTitle]);

  // `ready` goes after the first frame, so the app's own effects (its event subscriptions) are in
  // place before Lua sends the events it queued.
  const ready = useRef(false);
  useEffect(() => {
    if (args && !ready.current && rpc.live) {
      ready.current = true;
      rpc.notify("event", { action: "ready" });
    }
  }, [args, rpc]);

  useKeyboard((e) => {
    if (!focused || specKeys.current.length === 0) return;
    const k = keyName(e);
    const own = k ? specKeys.current.find((x) => fromNvimKey(x.key) === k) : undefined;
    if (own) rpc.notify("event", { action: "key", value: own.action });
  });

  const helpers = useRpcHelpers(rpc, setTitle, close);
  const ctx: AppContextValue = useMemo(
    () => ({ args: args ?? {}, rpc, theme, size, focused, title, titleDanger, busy, bus, ...helpers }),
    [args, rpc, theme, size, focused, title, titleDanger, busy, bus, helpers],
  );
  if (!args) return <box />;
  return (
    <ThemeProvider theme={theme}>
      <Boundary onError={onError} fg={theme.tokens.danger}>
        <AppProvider value={ctx}>{createElement(Body, { main: p.main, args })}</AppProvider>
      </Boundary>
    </ThemeProvider>
  );
}
