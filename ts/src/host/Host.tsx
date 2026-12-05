// The generic host screen: a Window around a SectionList, fed by `mount`, `patch`, `theme` and
// `close` messages from Lua (live) or by a spec handed in (standalone and the script driver).
// It holds no plugin knowledge: Lua owns the data and the actions, this only draws and reports.
import { useTerminalDimensions } from "@opentui/react";
import { useEffect, useRef, useState } from "react";
import { DEFAULT_LEGEND_STYLE, type LegendStyle, legendStyleFromMount, type PriorityItem } from "../lib/legend.ts";
import type { PatchPayload } from "../lib/protocol.ts";
import { PROTOCOL } from "../lib/protocol.ts";
import type { Rpc } from "../lib/rpc.ts";
import { DEFAULT_THEME, type Theme, themeFromMessage } from "../lib/theme.ts";
import type { AnyEffect } from "../lib/ui/common.ts";
import { Confirm } from "../lib/ui/confirm/Confirm.tsx";
import type { ConfirmSpec } from "../lib/ui/confirm/model.ts";
import { Form } from "../lib/ui/form/Form.tsx";
import type { FormSpec } from "../lib/ui/form/model.ts";
import { Input } from "../lib/ui/input/Input.tsx";
import type { InputSpec } from "../lib/ui/input/model.ts";
import type { ListSpec } from "../lib/ui/section_list/model.ts";
import type { TableSpec } from "../lib/ui/table/model.ts";
import type { TabsSpec } from "../lib/ui/tabs/model.ts";
import type { TreeSpec } from "../lib/ui/tree/model.ts";
import type { DialogApi } from "../lib/ui/useDialog.ts";
import { Widget } from "../lib/ui/Widget.tsx";
import { DIALOG_MIN_SIZE, Window } from "../lib/ui/Window.tsx";
import { DEFAULT_ICONS, type Level, type LevelIcons } from "../lib/ui/window_view.ts";
import { VERSION } from "../version.ts";

/** What a mount can carry: the kinds of window the host knows. */
export type AnySpec = ListSpec | TableSpec | TreeSpec | TabsSpec | ConfirmSpec | InputSpec | FormSpec;
export const KINDS = ["list", "table", "tree", "tabs", "confirm", "input", "form"] as const;
const BODIES = ["list", "table", "tree", "tabs"];

export interface HostProps {
  rpc: Rpc;
  /** A spec to show at once (standalone, driver). Live hosts wait for `mount`. */
  spec?: AnySpec;
  theme?: Theme;
  /** The window ends: reason is what `closing` carries. */
  onExit: (reason: string) => void;
  /** Sees every effect (the driver records them). */
  observe?: (e: AnyEffect) => void;
  /** Overrides the terminal size (the driver pins it). */
  size?: { w: number; h: number };
  /** Milliseconds the cursor rests before a preview is asked for (the driver uses 0). */
  debounce?: number;
}

export function HostApp(p: HostProps) {
  const dims = useTerminalDimensions();
  const size = p.size ?? { w: dims.width, h: dims.height };
  const [spec, setSpec] = useState<AnySpec | null>(p.spec ?? null);
  const [mounts, setMounts] = useState(0);
  const [theme, setTheme] = useState<Theme>(p.theme ?? DEFAULT_THEME);
  const [legend, setLegend] = useState<PriorityItem[]>([]);
  const [legendStyle, setLegendStyle] = useState<LegendStyle>(DEFAULT_LEGEND_STYLE);
  const [icons, setIcons] = useState<LevelIcons>(DEFAULT_ICONS);
  const widget = useRef<DialogApi | null>(null);
  const rpc = p.rpc;

  const exit = useRef(p.onExit);
  exit.current = p.onExit;
  useEffect(() => {
    const off = [
      rpc.on("mount", (m) => {
        const spec = m.spec as unknown as AnySpec;
        if (!(KINDS as readonly string[]).includes(spec?.kind)) return;
        setTheme(themeFromMessage(m.theme as never));
        const st = m.settings as { legend?: unknown; rules?: unknown } | undefined;
        setLegendStyle(legendStyleFromMount(st?.legend ?? m.legend, st?.rules));
        if (m.icons && typeof m.icons === "object") setIcons({ ...DEFAULT_ICONS, ...(m.icons as LevelIcons) });
        setSpec(spec);
        setMounts((n) => n + 1);
      }),
      rpc.on("theme", (m) => setTheme(themeFromMessage(m as never))),
      rpc.on("patch", (m) => widget.current?.dispatch({ type: "patch", ops: (m as unknown as PatchPayload).ops })),
      rpc.on("close", (m) => exit.current(String(m.reason ?? "close"))),
    ];
    if (rpc.live)
      rpc
        .request("hello", { protocol: PROTOCOL, binary_version: VERSION, kind: "host", chan: rpc.chan })
        .catch(() => exit.current("error"));
    return () => {
      for (const f of off) f();
    };
  }, [rpc]);

  const ready = useRef(false);
  useEffect(() => {
    if (spec && !ready.current && rpc.live) {
      ready.current = true;
      rpc.notify("event", { action: "ready" });
    }
  }, [spec, rpc]);

  if (!spec) return <box />;
  const effect = (e: AnyEffect) => {
    p.observe?.(e);
    if (e.type === "quit") p.onExit("quit");
    else rpc.notify("event", e.event as never);
  };
  const body = (inner: { w: number; h: number }) => {
    const keys = spec.kind === "confirm" || spec.kind === "input" || spec.kind === "form" ? spec.keys : undefined;
    const props = { size: inner, apiRef: widget, onLegend: setLegend, onEffect: effect, keys };
    switch (spec.kind) {
      case "list":
      case "table":
      case "tree":
      case "tabs":
        return <Widget key={mounts} spec={spec} debounce={p.debounce} {...props} />;
      case "confirm":
        return <Confirm key={mounts} spec={spec} {...props} />;
      case "input":
        return <Input key={mounts} spec={spec} {...props} />;
      case "form":
        return <Form key={mounts} spec={spec} {...props} />;
    }
  };
  return (
    <Window
      title={spec.title ?? ""}
      theme={theme}
      size={size}
      rpc={rpc}
      legend={legend}
      min={BODIES.includes(spec.kind) ? undefined : DIALOG_MIN_SIZE}
      danger={spec.kind === "confirm" && spec.danger === true}
      level={spec.kind === "confirm" ? (spec.level as Level | undefined) : undefined}
      icons={icons}
      legendStyle={legendStyle}
    >
      {body}
    </Window>
  );
}
