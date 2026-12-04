// The generic host screen: a Window around a SectionList, fed by `mount`, `patch`, `theme` and
// `close` messages from Lua (live) or by a spec handed in (standalone and the script driver).
// It holds no plugin knowledge: Lua owns the data and the actions, this only draws and reports.
import { useTerminalDimensions } from "@opentui/react";
import { useEffect, useRef, useState } from "react";
import type { PriorityItem } from "../lib/legend.ts";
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
import { SectionList } from "../lib/ui/section_list/SectionList.tsx";
import type { DialogApi } from "../lib/ui/useDialog.ts";
import { DIALOG_MIN_SIZE, Window } from "../lib/ui/Window.tsx";
import { VERSION } from "../version.ts";

/** What a mount can carry: the kinds of window the host knows. */
export type AnySpec = ListSpec | ConfirmSpec | InputSpec | FormSpec;
export const KINDS = ["list", "confirm", "input", "form"] as const;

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
}

export function HostApp(p: HostProps) {
  const dims = useTerminalDimensions();
  const size = p.size ?? { w: dims.width, h: dims.height };
  const [spec, setSpec] = useState<AnySpec | null>(p.spec ?? null);
  const [mounts, setMounts] = useState(0);
  const [theme, setTheme] = useState<Theme>(p.theme ?? DEFAULT_THEME);
  const [legend, setLegend] = useState<PriorityItem[]>([]);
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
    const props = { size: inner, apiRef: widget, onLegend: setLegend, onEffect: effect };
    switch (spec.kind) {
      case "list":
        return <SectionList key={mounts} spec={spec} {...props} />;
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
      min={spec.kind === "list" ? undefined : DIALOG_MIN_SIZE}
      danger={spec.kind === "confirm" && spec.danger === true}
    >
      {body}
    </Window>
  );
}
