// The generic host screen: a Window around a SectionList, fed by `mount`, `patch`, `theme` and
// `close` messages from Lua (live) or by a spec handed in (standalone and the script driver).
// It holds no plugin knowledge: Lua owns the data and the actions, this only draws and reports.
import { useTerminalDimensions } from "@opentui/react";
import { useEffect, useRef, useState } from "react";
import {
  DEFAULT_LEGEND_STYLE,
  footerItems,
  footerWidth,
  type LegendStyle,
  legendStyleFromMount,
  type PriorityItem,
} from "../lib/legend.ts";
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

/** A window Lua stacked on this one: it lives in this process and speaks as its own session. */
interface Overlay {
  id: string;
  rpc: Rpc;
  /** The inner size Lua asked for, in cells; the box is that plus its border, never more than the parent. */
  w: number;
  h: number;
}

/** The overlay's outer box: the size asked for plus the border, widened to its legend, never beyond `room`. */
export function overlayBox(
  o: { w: number; h: number },
  legendW: number,
  room: { w: number; h: number },
): { w: number; h: number; left: number; top: number } {
  const w = Math.min(Math.max(o.w + 2, legendW + 2), room.w);
  const h = Math.min(o.h + 2, room.h);
  return { w, h, left: Math.floor((room.w - w) / 2), top: Math.floor((room.h - h) / 2) };
}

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
  /** False hands the keyboard to a window on top (a stacked window, or the parent while one is open). */
  active?: boolean;
  /** Draws the border, title and legend itself, inside a parent's process (a stacked window). Default: when not inside Neovim. */
  chrome?: boolean;
  /** Told the width the legend needs, so a stacked window can be at least as wide as its legend. */
  onLegendWidth?: (w: number) => void;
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
  const [title, setTitle] = useState<{ text?: string; danger?: boolean }>({});
  const [overlays, setOverlays] = useState<Overlay[]>([]);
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
      rpc.on("patch", (m) => {
        const ops = (m as unknown as PatchPayload).ops;
        widget.current?.dispatch({ type: "patch", ops });
        // inside Neovim the float's border shows the title; a window drawn by this process shows it itself
        for (const op of ops) {
          if (op.path === "title" && typeof op.value === "string") setTitle((t) => ({ ...t, text: op.value as string }));
          else if (op.path === "danger") setTitle((t) => ({ ...t, danger: op.value === true }));
        }
      }),
      rpc.on("close", (m) => exit.current(String(m.reason ?? "close"))),
      // a window Lua stacked on this one: drawn here instead of in a process of its own
      rpc.on("child_open", (m) => {
        const id = String(m.child ?? "");
        const child = id ? rpc.child?.(id) : undefined;
        if (!child) return;
        const o = { id, rpc: child, w: Number(m.width) || 0, h: Number(m.height) || 0 };
        setOverlays((all) => [...all.filter((x) => x.id !== id), o]);
      }),
      rpc.on("child_drop", (m) => {
        const id = String(m.child ?? "");
        setOverlays((all) => {
          for (const o of all) if (o.id === id) o.rpc.close();
          return all.filter((x) => x.id !== id);
        });
      }),
    ];
    if (rpc.live)
      rpc
        .request("hello", {
          protocol: PROTOCOL,
          binary_version: VERSION,
          kind: "host",
          chan: rpc.chan,
          ...(rpc.child ? { features: ["child"] } : {}),
        })
        .catch(() => exit.current("error"));
    return () => {
      for (const f of off) f();
    };
  }, [rpc]);

  const legendKey = JSON.stringify(legend);
  const { onLegendWidth } = p;
  // biome-ignore lint/correctness/useExhaustiveDependencies: legendKey is the content of legend
  useEffect(() => {
    if (!onLegendWidth) return;
    const shown = footerItems(legend.map((i) => [i.key, i.desc] as const));
    onLegendWidth(legendStyle.position === "bottom" ? footerWidth(shown, legendStyle.separator) : 0);
  }, [legendKey, legendStyle, onLegendWidth]);

  /** A stacked window ended (by itself or because Lua dropped it): say so, then take it off the screen. */
  const ended = useRef(new Set<string>());
  const endOverlay = async (o: Overlay, reason: string) => {
    if (ended.current.has(o.id)) return;
    ended.current.add(o.id);
    // `closing` goes first and is awaited, so Lua has the reason before it hears the window is gone
    await o.rpc.request("closing", { reason }, 1000).catch(() => {});
    o.rpc.notify("child_closed", { reason });
    setOverlays((all) => all.filter((x) => x.id !== o.id));
    o.rpc.close();
    ended.current.delete(o.id);
  };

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
    const props = {
      size: inner,
      apiRef: widget,
      onLegend: setLegend,
      onEffect: effect,
      keys,
      active: (p.active ?? true) && overlays.length === 0,
    };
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
  const main = (
    <Window
      title={title.text ?? spec.title ?? ""}
      theme={theme}
      size={size}
      rpc={rpc}
      legend={legend}
      min={BODIES.includes(spec.kind) ? undefined : DIALOG_MIN_SIZE}
      chrome={p.chrome}
      danger={title.danger ?? (spec.kind === "confirm" && spec.danger === true)}
      level={spec.kind === "confirm" ? (spec.level as Level | undefined) : undefined}
      icons={icons}
      legendStyle={legendStyle}
    >
      {body}
    </Window>
  );
  if (overlays.length === 0) return main;
  return (
    <>
      {main}
      {overlays.map((o, i) => (
        <OverlayHost key={o.id} o={o} room={size} theme={theme} top={i === overlays.length - 1} onEnd={(r) => void endOverlay(o, r)} />
      ))}
    </>
  );
}

/** One stacked window: a nested host over the parent, centred, with its own border, title and legend. */
function OverlayHost(p: { o: Overlay; room: { w: number; h: number }; theme: Theme; top: boolean; onEnd: (reason: string) => void }) {
  const [legendW, setLegendW] = useState(0);
  const box = overlayBox(p.o, legendW, p.room);
  return (
    <box position="absolute" left={box.left} top={box.top} width={box.w} height={box.h} zIndex={10}>
      <HostApp
        rpc={p.o.rpc}
        theme={p.theme}
        size={{ w: box.w, h: box.h }}
        chrome
        active={p.top}
        onLegendWidth={setLegendW}
        onExit={p.onEnd}
      />
    </box>
  );
}
