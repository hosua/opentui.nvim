// The preview pane's state and its pure rules: where it goes, whether it fits, which row it shows.
// Used by with_preview.ts (the composite that adds a pane to any body) and view.ts (the rows).
import type { Size } from "../../layout.ts";

export type PreviewPosition = "right" | "bottom";

export interface PreviewSpec {
  position?: PreviewPosition;
  /** A fraction (0.2 to 0.7) of the window the pane takes. Default 0.45 right, 0.4 bottom. */
  size?: number;
  has_on_preview?: boolean;
}

/** What Lua sends for one row (`patch` path `preview`). */
export interface PreviewContent {
  row: string;
  kind: "lines" | "diff" | "code" | "error" | "empty" | "loading";
  lines?: string[];
  /** A filetype name for `code`. */
  lang?: string;
  message?: string;
  title?: string;
}

export interface PvState {
  spec: PreviewSpec;
  /** `p` toggles it. */
  visible: boolean;
  /** The row the cursor is on. */
  row?: string;
  /** The row whose preview waits for its debounce. */
  pending?: string;
  content?: PreviewContent;
  scroll: number;
}

/** Smallest list width / pane width / heights for each layout; below them the pane is dropped. */
export const MIN = { listW: 30, paneW: 26, listH: 6, paneH: 5, bottomW: 24 };

export const initPv = (spec: PreviewSpec): PvState => ({ spec, visible: true, scroll: 0 });

export const positionOf = (spec: PreviewSpec): PreviewPosition => spec.position ?? "right";

export interface Layout {
  /** The size the body gets. */
  inner: Size;
  /** The pane's size and where the divider goes, when the pane is drawn. */
  pane?: { size: Size; position: PreviewPosition };
}

/** Whether a window of `size` has room for the pane at all. */
export function fits(spec: PreviewSpec, size: Size): boolean {
  if (positionOf(spec) === "right") return size.w >= MIN.listW + MIN.paneW + 1;
  return size.w >= MIN.bottomW && size.h >= MIN.listH + MIN.paneH + 1;
}

export function layout(pv: PvState, size: Size): Layout {
  if (!pv.visible || !fits(pv.spec, size)) return { inner: size };
  const pos = positionOf(pv.spec);
  const frac = Math.min(0.7, Math.max(0.2, pv.spec.size ?? (pos === "right" ? 0.45 : 0.4)));
  if (pos === "right") {
    const paneW = Math.max(MIN.paneW, Math.min(size.w - MIN.listW - 1, Math.floor(size.w * frac)));
    return { inner: { w: size.w - paneW - 1, h: size.h }, pane: { size: { w: paneW, h: size.h }, position: pos } };
  }
  const paneH = Math.max(MIN.paneH, Math.min(size.h - MIN.listH - 1, Math.floor(size.h * frac)));
  return { inner: { w: size.w, h: size.h - paneH - 1 }, pane: { size: { w: size.w, h: paneH }, position: pos } };
}

/** Text of a content block as drawn: tabs and carriage returns made safe. */
export const cleanLine = (l: string): string => l.replace(/\r/g, "").replace(/\t/g, "  ");

export const bodyHeight = (pane: { size: Size; position: PreviewPosition }): number => pane.size.h - (pane.position === "right" ? 1 : 0);

export function maxScroll(pv: PvState, pane: { size: Size; position: PreviewPosition }): number {
  const n = pv.content?.lines?.length ?? 0;
  return Math.max(0, n - bodyHeight(pane));
}
