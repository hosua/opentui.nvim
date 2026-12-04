export interface Size {
  w: number;
  h: number;
}

export const clamp = (n: number, lo: number, hi: number) => Math.max(lo, Math.min(hi, n));

/** First index to draw so the cursor stays on screen, roughly centered. */
export function scrollTop(cursor: number, total: number, rows: number): number {
  if (total <= rows) return 0;
  return Math.max(0, Math.min(cursor - Math.floor(rows / 2), total - rows));
}

/** True when the terminal is below the size an app was designed for. */
export const tooSmall = (size: Size, min: Size): boolean => size.w < min.w || size.h < min.h;

// Two-column layout, ported from keymap-helper's lua/keymap-helper/layout.lua. Pure numbers.

/** Cells between the two columns. */
export const GUTTER = 2;
/** The shortest description kept when a column is squeezed. */
export const MIN_DESC = 24;

/**
 * One column or two. Two when each column of the window that will exist anyway (the content's
 * two columns, or the legend if wider, capped by `avail`) is wide enough: the whole content, or
 * at least `minCol` (a row with its description cut to MIN_DESC cells).
 */
export function ncols(
  option: "auto" | 1 | 2,
  o: { avail: number; content: number; nblocks: number; minCol: number; minWidth?: number },
): 1 | 2 {
  if (option === 1 || o.nblocks < 2) return 1;
  if (option === 2) return 2;
  const width = Math.min(Math.max(2 * o.content + GUTTER, o.minWidth ?? 0), o.avail);
  const col = Math.floor((width - GUTTER) / 2);
  return col >= Math.min(o.content, o.minCol) ? 2 : 1;
}

export interface Block {
  /** Lines the block takes, including its trailing blank line. */
  h: number;
  /** True when the block starts with a blank line that is dropped at the top of a column. */
  leadBlank?: boolean;
}

function spanHeight(blocks: readonly Block[], i: number, j: number): number {
  if (i > j) return 0;
  let h = 0;
  for (let k = i; k <= j; k++) h += (blocks[k] as Block).h;
  if ((blocks[i] as Block).leadBlank) h -= 1;
  return h;
}

/**
 * Where to cut the ordered blocks into a left and a right column so the taller of the two is as
 * short as possible. The left column wins a tie, so reading order fills it first; blocks never
 * split. Returns how many blocks the left column holds (0-based count: `blocks.slice(0, n)`).
 */
export function balance(blocks: readonly Block[]): number {
  let best = blocks.length;
  let bestH = Number.POSITIVE_INFINITY;
  for (let k = 1; k <= blocks.length; k++) {
    const h = Math.max(spanHeight(blocks, 0, k - 1), spanHeight(blocks, k, blocks.length - 1));
    if (h < bestH) {
      best = k;
      bestH = h;
    }
  }
  return best;
}
