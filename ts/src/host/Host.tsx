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
import type { Effect, ListSpec } from "../lib/ui/section_list/model.ts";
import { SectionList, type SectionListApi } from "../lib/ui/section_list/SectionList.tsx";
import { Window } from "../lib/ui/Window.tsx";
import { VERSION } from "../version.ts";

export interface HostProps {
  rpc: Rpc;
  /** A spec to show at once (standalone, driver). Live hosts wait for `mount`. */
  spec?: ListSpec;
  theme?: Theme;
  /** The window ends: reason is what `closing` carries. */
  onExit: (reason: string) => void;
  /** Sees every effect (the driver records them). */
  observe?: (e: Effect) => void;
  /** Overrides the terminal size (the driver pins it). */
  size?: { w: number; h: number };
}

export function HostApp(p: HostProps) {
  const dims = useTerminalDimensions();
  const size = p.size ?? { w: dims.width, h: dims.height };
  const [spec, setSpec] = useState<ListSpec | null>(p.spec ?? null);
  const [mounts, setMounts] = useState(0);
  const [theme, setTheme] = useState<Theme>(p.theme ?? DEFAULT_THEME);
  const [legend, setLegend] = useState<PriorityItem[]>([]);
  const list = useRef<SectionListApi | null>(null);
  const rpc = p.rpc;

  const exit = useRef(p.onExit);
  exit.current = p.onExit;
  useEffect(() => {
    const off = [
      rpc.on("mount", (m) => {
        const spec = m.spec as unknown as ListSpec;
        if (spec?.kind !== "list") return;
        setTheme(themeFromMessage(m.theme as never));
        setSpec(spec);
        setMounts((n) => n + 1);
      }),
      rpc.on("theme", (m) => setTheme(themeFromMessage(m as never))),
      rpc.on("patch", (m) => list.current?.dispatch({ type: "patch", ops: (m as unknown as PatchPayload).ops })),
      rpc.on("close", (m) => exit.current(String(m.reason ?? "close"))),
    ];
    if (rpc.live)
      rpc
        .request("hello", { protocol: PROTOCOL, binary_version: VERSION, kind: "list", chan: rpc.chan })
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
  return (
    <Window title={spec.title ?? ""} theme={theme} size={size} rpc={rpc} legend={legend}>
      {(inner) => (
        <SectionList
          key={mounts}
          spec={spec}
          size={inner}
          apiRef={list}
          onLegend={setLegend}
          onEffect={(e) => {
            p.observe?.(e);
            if (e.type === "quit") p.onExit("quit");
            else rpc.notify("event", e.event as never);
          }}
        />
      )}
    </Window>
  );
}
