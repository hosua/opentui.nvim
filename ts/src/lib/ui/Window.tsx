// Window: the root of every screen. It applies the theme, publishes the legend (over RPC inside
// Neovim, through the old file feed for legacy consumers), shows TooSmall when there is no room,
// and draws its own border, title and legend rows when it runs outside Neovim.
import { type ReactNode, useEffect } from "react";
import { footerItems, type LegendItem, type LegendStyle, legendDropOrder, type PriorityItem, publishLegend } from "../legend.ts";
import { fit, type Row } from "../rows.ts";
import type { Rpc } from "../rpc.ts";
import { type Theme, ThemeProvider } from "../theme.ts";
import { paint } from "../truecolor.ts";
import { Line, TooSmall } from "../ui.tsx";
import { chrome, type Level, type LevelIcons } from "./window_view.ts";

export const MIN_SIZE = { w: 28, h: 6 };
/** A dialog is a few rows: confirm, input and form ask for less room than a list. */
export const DIALOG_MIN_SIZE = { w: 20, h: 3 };

export interface WindowProps {
  title: string;
  theme: Theme;
  size: { w: number; h: number };
  rpc: Rpc;
  /** The legend of the current mode; published whenever it changes. */
  legend: readonly PriorityItem[];
  /** The smallest size worth drawing; below it the window asks for more room. Default MIN_SIZE. */
  min?: { w: number; h: number };
  /** The title in the danger colour (a confirm that destroys something). */
  danger?: boolean;
  /** The level colours the title and puts its glyph in front (standalone chrome). */
  level?: Level;
  /** The level glyphs (`setup({ icons })`); the mount message carries them. */
  icons?: LevelIcons;
  /** How the legend is drawn (`setup({ legend })`); the mount message carries it. */
  legendStyle?: LegendStyle;
  /** Draws the border, title and legend itself. Default: when not inside Neovim. */
  chrome?: boolean;
  children: (inner: { w: number; h: number }) => ReactNode;
}

/** The `legend` message: items with icon keys and the drop order the float's footer must follow. */
export function legendMessage(items: readonly PriorityItem[]) {
  const shown: LegendItem[] = footerItems(items.map((i) => [i.key, i.desc] as const));
  return {
    items: items.map((i, n) => ({ key: (shown[n] as LegendItem)[0], desc: i.desc, priority: i.priority ?? 1 })),
    drop: legendDropOrder(items).map((k) => (footerItems([[k, ""]])[0] as LegendItem)[0]),
  };
}

/** Publish the legend now: RPC when connected, else the legacy file feed. */
export function publish(rpc: Rpc, items: readonly PriorityItem[]): void {
  if (rpc.live) rpc.notify("legend", legendMessage(items));
  else publishLegend(items.map((i) => [i.key, i.desc] as const));
}

export function Window(p: WindowProps) {
  const own = p.chrome ?? !p.rpc.live;
  const key = JSON.stringify(p.legend);
  // biome-ignore lint/correctness/useExhaustiveDependencies: key is the content of legend
  useEffect(() => {
    if (p.rpc.live) publish(p.rpc, p.legend);
  }, [key, p.rpc]);

  const tc = p.theme.truecolor;
  const min = p.min ?? MIN_SIZE;
  if (p.size.w < min.w || p.size.h < min.h) {
    return (
      <ThemeProvider theme={p.theme}>
        <TooSmall size={p.size} min={min} tc={tc} />
      </ThemeProvider>
    );
  }
  const inner = own ? { w: p.size.w - 2, h: p.size.h - 2 } : p.size;
  if (!own) return <ThemeProvider theme={p.theme}>{p.children(inner)}</ThemeProvider>;
  // Standalone: the chrome is rows, so the body is drawn by the caller between the border rows.
  const top = chrome([], {
    w: p.size.w,
    h: p.size.h,
    title: p.title,
    legend: p.legend,
    theme: p.theme,
    danger: p.danger,
    level: p.level,
    icons: p.icons,
    legendStyle: p.legendStyle,
  });
  const bottom = top[top.length - 1] as Row;
  const bg = p.theme.transparent ? undefined : p.theme.tokens.bg;
  const edge = paint(p.theme.tokens.border, tc);
  const side = Array.from({ length: inner.h }, () => "│").join("\n");
  return (
    <ThemeProvider theme={p.theme}>
      <box width={p.size.w} height={p.size.h} flexDirection="column" backgroundColor={bg}>
        <Line row={fit(top[0] as Row, p.size.w, bg)} tc={tc} />
        <box flexDirection="row" height={inner.h} flexShrink={0}>
          <text fg={edge} width={1} flexShrink={0}>
            {side}
          </text>
          <box width={inner.w} height={inner.h} flexShrink={0} flexDirection="column">
            {p.children(inner)}
          </box>
          <text fg={edge} width={1} flexShrink={0}>
            {side}
          </text>
        </box>
        <Line row={fit(bottom, p.size.w, bg)} tc={tc} />
      </box>
    </ThemeProvider>
  );
}
