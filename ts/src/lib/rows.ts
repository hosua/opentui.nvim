// Rows of styled text, built as plain data. A row is a list of segments; the views
// turn them into <span>s, and tests read them as strings. Nothing here touches a renderer.
import { grid, type LegendItem } from "./legend.ts";
import { C } from "./palette.ts";

export interface Seg {
  t: string;
  fg?: string;
  bg?: string;
  bold?: boolean;
  italic?: boolean;
  underline?: boolean;
  /** A danger/warn/ok/info colour: the selection band keeps it only where it stays readable. */
  meaning?: boolean;
}
export type Row = Seg[];

export const width = (s: string) => Bun.stringWidth(s);
export const pad = (s: string, w: number) => s + " ".repeat(Math.max(0, w - width(s)));
export const rowText = (r: Row): string => r.map((s) => s.t).join("");
export const blank = (w: number, bg?: string): Row => [{ t: " ".repeat(w), bg }];

/** Cut text to `w` columns, ending in an ellipsis when something was dropped. */
export function clip(text: string, w: number): string {
  if (w <= 0) return "";
  if (width(text) <= w) return text;
  let out = "";
  for (const ch of text) {
    if (width(out + ch) > w - 1) break;
    out += ch;
  }
  return `${out}…`;
}

/** Fit a row to exactly `w` columns: clip, then pad with `bg`. */
export function fit(row: Row, w: number, bg?: string): Row {
  const out: Row = [];
  let used = 0;
  for (const seg of row) {
    const room = w - used;
    if (room <= 0) break;
    const text = width(seg.t) > room ? clip(seg.t, room) : seg.t;
    out.push({ ...seg, t: text });
    used += width(text);
  }
  if (used < w) out.push({ t: " ".repeat(w - used), bg });
  return out;
}

/** A pane's title bar: bold title on the left, dim note on the right. */
export function paneHeader(title: string, right: string, w: number, active: boolean, bg: string): Row {
  const left = ` ${title}`;
  const gap = Math.max(1, w - width(left) - width(right) - 1);
  return fit(
    [
      { t: left, fg: active ? C.text : C.grey, bold: true, bg: C.bar },
      { t: " ".repeat(gap), bg: C.bar },
      { t: `${right} `, fg: C.dim, bg: C.bar },
    ],
    w,
    C.bar,
  ).map((seg) => ({ ...seg, bg: seg.bg ?? bg }));
}

/** The legend as aligned rows: bright keys, grey descriptions. */
export function legendRows(items: readonly LegendItem[], w: number, minRows = 0, bg: string = C.page): Row[] {
  const g = grid(items, w, minRows);
  return g.cells.map((cells) => {
    const row: Row = [];
    for (const c of cells) {
      if (!c) {
        row.push({ t: " ".repeat(g.cell), bg });
        continue;
      }
      const [k, d] = c;
      row.push({ t: ` ${pad(k, g.keyWidth)} `, fg: C.key, bold: true, bg });
      row.push({ t: pad(d, g.cell - g.keyWidth - 2), fg: C.grey, bg });
    }
    return fit(row, w, bg);
  });
}
