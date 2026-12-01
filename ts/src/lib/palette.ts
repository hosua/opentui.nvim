// Semantic colours, built only from the named variables in colors.ts. Everything sits on
// a dark page and reads on any theme-neutral terminal; yellow is reserved for "needs
// attention" so a category never borrows it.
import * as c from "./colors.ts";

export const C = {
  page: c.slate900,
  left: c.navy850,
  mid: c.slate900,
  right: c.navy950,
  bar: c.slate800,
  text: c.slate100,
  grey: c.slate400,
  dim: c.slate500,
  cursorFocus: c.blue900,
  cursorBlur: c.slate800,
  range: c.blue950,
  error: c.red400,
  warn: c.amber400,
  ok: c.green400,
  info: c.blue400,
  key: c.slate200,
  match: c.cyan400,
  danger: c.red400,
} as const;

/** One slot per category; the same slot is the same color everywhere. */
export const CATEGORY_COLORS = [
  c.blue400,
  c.teal400,
  c.green400,
  c.lime400,
  c.orange400,
  c.pink400,
  c.violet400,
  c.cyan400,
  c.rose400,
  c.sky400,
  c.indigo400,
  c.fuchsia400,
] as const;

const MODE_COLORS: Record<string, string> = {
  n: c.blue400,
  i: c.green400,
  v: c.purple400,
  x: c.purple400,
  s: c.purple400,
  o: c.orange400,
  t: c.teal400,
  c: c.pink400,
  l: c.amber400,
};

export const modeColor = (m: string): string => MODE_COLORS[m] ?? C.grey;

export const levelColor = (l: "info" | "ok" | "warn" | "error" | "dim"): string =>
  l === "ok" ? C.ok : l === "warn" ? C.warn : l === "error" ? C.error : l === "dim" ? C.dim : C.info;
