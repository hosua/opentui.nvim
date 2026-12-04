// Reusable React pieces for OpenTUI apps: styled lines, a centered popup, pane headers,
// the "terminal too small" screen, the legend, and the vim-like list navigation hook.
// Plugins import them from "opentui-nvim/ui"; the binary supplies the single copy.
import { useKeyboard } from "@opentui/react";
import type { ReactNode } from "react";
import { useCallback, useEffect, useRef, useState } from "react";
import { keyName } from "./keys.ts";
import { type LegendItem, publishLegend } from "./legend.ts";
import { initNav, type Nav, type NavAction, type NavCtx, navKey } from "./nav.ts";
import { C } from "./palette.ts";
import { legendRows, paneHeader as paneHeaderRow, type Row } from "./rows.ts";
import { paint } from "./truecolor.ts";

/** One row of styled segments, drawn with truecolor or the xterm-256 snap. */
export function Line({ row, tc }: { row: Row; tc: boolean }) {
  return (
    <text height={1} wrapMode="none">
      {row.map((g, i) => {
        let node = (
          <span key={i} fg={paint(g.fg ?? C.text, tc)} bg={paint(g.bg, tc)}>
            {g.t}
          </span>
        );
        if (g.underline) node = <u key={i}>{node}</u>;
        if (g.italic) node = <i key={i}>{node}</i>;
        if (g.bold) node = <b key={i}>{node}</b>;
        return node;
      })}
    </text>
  );
}

/** Rows stacked one per line; `onClickRow` makes each clickable. */
export function Rows({ rows, tc, onClickRow }: { rows: Row[]; tc: boolean; onClickRow?: (i: number) => void }) {
  return (
    <>
      {rows.map((r, i) => (
        <box key={i} height={1} flexShrink={0} onMouseDown={onClickRow ? () => onClickRow(i) : undefined}>
          <Line row={r} tc={tc} />
        </box>
      ))}
    </>
  );
}

/** A pane's title bar. */
export function PaneHeader(p: { title: string; right?: string; width: number; active?: boolean; bg: string; tc: boolean }) {
  return <Line tc={p.tc} row={paneHeaderRow(p.title, p.right ?? "", p.width, p.active ?? true, p.bg)} />;
}

/** The key legend as aligned columns, bright keys and grey descriptions. */
export function Legend({ items, width, minRows, tc }: { items: readonly LegendItem[]; width: number; minRows?: number; tc: boolean }) {
  return <Rows tc={tc} rows={legendRows(items, width, minRows)} />;
}

/** A bordered box centered on the screen, a third of the way down. */
export function Popup(p: {
  rows: Row[];
  width: number;
  term: { w: number; h: number };
  title?: string;
  color?: string;
  tc: boolean;
  children?: ReactNode;
}) {
  const color = paint(p.color ?? C.info, p.tc);
  return (
    <box
      position="absolute"
      left={Math.max(0, Math.floor((p.term.w - p.width) / 2))}
      top={Math.max(1, Math.floor((p.term.h - p.rows.length - 2) / 3))}
      width={p.width}
      height={p.rows.length + 2}
      border
      borderStyle="rounded"
      borderColor={color}
      title={p.title}
      titleColor={color}
      backgroundColor={paint(C.bar, p.tc)}
    >
      <Rows tc={p.tc} rows={p.rows} />
      {p.children}
    </box>
  );
}

/** Shown instead of the app when the terminal is below the size it was designed for. */
export function TooSmall({ size, min, tc }: { size: { w: number; h: number }; min: { w: number; h: number }; tc: boolean }) {
  return (
    <box width={size.w} height={size.h} backgroundColor={paint(C.page, tc)}>
      <text fg={paint(C.warn, tc)}>{`terminal too small: ${size.w}x${size.h}, need ${min.w}x${min.h}`}</text>
    </box>
  );
}

export interface ListNav {
  nav: Nav;
  /** Replace the navigation state, e.g. to move the cursor after the list changed. */
  set: (n: Nav) => void;
}

/**
 * Vim-like navigation over a list: j k gg G, C-d C-u C-f C-b, / n N, Enter, q. Returns the
 * state; `onAction` fires for "quit" and "select". `active` false stops it reading keys
 * (a popup has the keyboard).
 */
export function useListNav(ctx: NavCtx, onAction?: (a: NavAction, nav: Nav) => void, active = true): ListNav {
  const [nav, setNav] = useState<Nav>(initNav());
  const ref = useRef(nav);
  const ctxRef = useRef(ctx);
  ctxRef.current = ctx;
  const set = useCallback((n: Nav) => {
    ref.current = n;
    setNav(n);
  }, []);
  useKeyboard((e) => {
    if (!active) return;
    const key = keyName(e);
    if (!key) return;
    const r = navKey(ref.current, key, ctxRef.current);
    set(r.nav);
    if (r.action) onAction?.(r.action, r.nav);
  });
  return { nav, set };
}

/** Keep the nvim float's footer legend in step with `items` (call with the current mode's keys). */
export function usePublishLegend(items: readonly LegendItem[]): void {
  const key = JSON.stringify(items);
  // biome-ignore lint/correctness/useExhaustiveDependencies: `key` is the content of `items`
  useEffect(() => {
    publishLegend(items);
  }, [key]);
}

export { SectionList } from "./ui/section_list/SectionList.tsx";
// The window widgets, importable from the same specifier as the pieces above.
export { Window } from "./ui/Window.tsx";
