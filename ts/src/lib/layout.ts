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
