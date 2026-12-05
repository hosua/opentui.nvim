// The preview pane's state and its pure rules: where it goes, whether it fits, which row it shows.
// Used by with_preview.ts (the composite that adds a pane to any body) and view.ts (the rows).
import type { Size } from "../../layout.ts";

export type PreviewPosition = "right" | "bottom";

export interface PreviewSpec {
  position?: PreviewPosition;
  /** A fraction (0.2 to 0.7) of the window the pane takes. Default 0.45 right, 0.4 bottom. */
  size?: number;
  has_on_preview?: boolean;
  /** The pane gives way as soon as the body would lose width (no cap), so a wide table keeps its columns. */
  body_first?: boolean;
}

/** What Lua sends for one row (`patch` path `preview`). */
export interface PreviewContent {
  row: string;
  kind: "lines" | "diff" | "code" | "markdown" | "styled" | "error" | "empty" | "loading";
  lines?: string[];
  /** `styled`: each line as pieces, a piece naming a theme token for its colour. */
  segs?: { t: string; hl?: string }[][];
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
  /** The spec handed `p` to the plugin: the pane has no toggle key and no legend entry for it. */
  freeP?: boolean;
  /** The cursor row's label, for the pane title until the preview brings its own (never the raw id). */
  label?: string;
  /** The width the body wants (its natural width, capped): the pane gives way when the body would shrink below it. */
  want?: number;
}

/** Smallest list width / pane width / heights for each layout; below them the pane is dropped. */
export const MIN = { listW: 30, paneW: 26, listH: 6, paneH: 5, bottomW: 24 };

/** The most width a body may ask for before the pane gives way to it: past this the pane wins. */
export const WANT_CAP = 56;

/** The most the body may ask for: `body_first` has no cap, so the pane yields before a column does. */
const capOf = (spec: PreviewSpec): number => (spec.body_first ? Number.POSITIVE_INFINITY : WANT_CAP);

/** The pane's title: the preview's own, else the row's label, else a plain word. Never the row id. */
export const titleOf = (pv: PvState): string => pv.content?.title ?? pv.label ?? "Preview";

export const initPv = (spec: PreviewSpec, free: readonly string[] = []): PvState => ({
  spec,
  visible: true,
  scroll: 0,
  freeP: free.includes("p"),
});

export const positionOf = (spec: PreviewSpec): PreviewPosition => spec.position ?? "right";

export interface Layout {
  /** The size the body gets. */
  inner: Size;
  /** The pane's size and where the divider goes, when the pane is drawn. */
  pane?: { size: Size; position: PreviewPosition };
}

/** Whether a window of `size` has room for the pane at all. */
export function fits(spec: PreviewSpec, size: Size, want = 0): boolean {
  if (positionOf(spec) === "right") return size.w >= Math.max(MIN.listW, Math.min(want, capOf(spec))) + MIN.paneW + 1;
  return size.w >= MIN.bottomW && size.h >= MIN.listH + MIN.paneH + 1;
}

export function layout(pv: PvState, size: Size): Layout {
  if (!pv.visible || !fits(pv.spec, size, pv.want)) return { inner: size };
  const pos = positionOf(pv.spec);
  const frac = Math.min(0.7, Math.max(0.2, pv.spec.size ?? (pos === "right" ? 0.45 : 0.4)));
  if (pos === "right") {
    // The body keeps what it wants (up to the cap): the pane takes the rest, never less than its minimum.
    const keep = Math.max(MIN.listW, Math.min(pv.want ?? 0, capOf(pv.spec)));
    const paneW = Math.max(MIN.paneW, Math.min(size.w - keep - 1, Math.floor(size.w * frac)));
    return { inner: { w: size.w - paneW - 1, h: size.h }, pane: { size: { w: paneW, h: size.h }, position: pos } };
  }
  const paneH = Math.max(MIN.paneH, Math.min(size.h - MIN.listH - 1, Math.floor(size.h * frac)));
  return { inner: { w: size.w, h: size.h - paneH - 1 }, pane: { size: { w: size.w, h: paneH }, position: pos } };
}

/** Text of a content block as drawn: tabs and carriage returns made safe. */
export const cleanLine = (l: string): string => l.replace(/\r/g, "").replace(/\t/g, "  ");

export const bodyHeight = (pane: { size: Size; position: PreviewPosition }): number => pane.size.h - (pane.position === "right" ? 1 : 0);

export function maxScroll(pv: PvState, pane: { size: Size; position: PreviewPosition }): number {
  const n = pv.content?.segs?.length ?? pv.content?.lines?.length ?? 0;
  return Math.max(0, n - bodyHeight(pane));
}
