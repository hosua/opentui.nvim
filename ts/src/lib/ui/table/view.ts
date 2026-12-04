// Table as rows: a header with the sort arrow, then one row per entry, the cursor as a band.
// Pure; frame tests assert on it.
import type { Size } from "../../layout.ts";
import { clip, fit, pad, type Row, type Seg, width } from "../../rows.ts";
import { type Theme, tokenColor } from "../../theme.ts";
import { bandRow, bgOf } from "../common.ts";
import { noteRow, scrolled, searchStatus } from "../flat_view.ts";
import { type ColumnSpec, rowList, sorted, type TableRow, type TableState } from "./model.ts";

const MEANING = ["danger", "warn", "ok", "info"];
export const ARROW = { asc: "▴", desc: "▾" } as const;

export interface TableView {
  /** Exactly `size.h` rows of `size.w` columns. */
  rows: Row[];
  /** Per screen line, the row id on it (undefined on the header, the status and blanks). */
  ids: (string | undefined)[];
  widths: number[];
}

const align = (text: string, w: number, a: ColumnSpec["align"]): string => {
  const t = clip(text, w);
  const gap = Math.max(0, w - width(t));
  if (a === "right") return " ".repeat(gap) + t;
  if (a === "center") return " ".repeat(Math.floor(gap / 2)) + t + " ".repeat(gap - Math.floor(gap / 2));
  return pad(t, w);
};

/**
 * Column widths for `avail` cells: fixed widths as given, auto columns as wide as their content (up to
 * 40), squeezed when too wide. A `fill` column is not capped: it is as wide as its content wants, takes
 * every cell the others leave when the window is wider, and gives way first when it is narrower.
 */
export function columnWidths(cols: readonly ColumnSpec[], rows: readonly TableRow[], avail: number, sortCol: string | undefined): number[] {
  const want = cols.map((c) => {
    if (c.width !== undefined) return c.width;
    const head = width(c.title) + (sortCol === c.id ? 2 : 0);
    return Math.min(c.fill ? Number.POSITIVE_INFINITY : 40, Math.max(head, ...rows.map((r) => width(r.cells[c.id] ?? ""))));
  });
  const widths = [...want];
  const gaps = 2 * Math.max(0, cols.length - 1);
  const fill = cols.findIndex((c) => c.fill);
  let over = widths.reduce((a, b) => a + b, 0) + gaps - avail;
  if (fill >= 0 && over !== 0) {
    // The fill column absorbs the difference, down to the 4 cells every column keeps.
    const others = widths.reduce((a, b, i) => (i === fill ? a : a + b), 0) + gaps;
    widths[fill] = Math.max(4, Math.min(avail - others, over < 0 ? avail - others : (widths[fill] as number)));
    over = widths.reduce((a, b) => a + b, 0) + gaps - avail;
  }
  // Squeeze the widest auto column first, then the widest fixed one, never below 4 cells.
  while (over > 0) {
    const cand = widths
      .map((w, i) => ({ w, i, auto: cols[i]?.width === undefined }))
      .filter((x) => x.w > 4)
      .sort((x, y) => Number(y.auto) - Number(x.auto) || y.w - x.w);
    const pick = cand[0];
    if (!pick) break;
    widths[pick.i] = pick.w - 1;
    over -= 1;
  }
  return widths;
}

/** The width the table wants: every column at its content width, the fill column included. */
export function naturalWidth(st: TableState): number {
  const cols = st.spec.columns;
  const w = columnWidths(cols, rowList(st.spec), 10_000, st.sort?.column);
  const fill = cols.findIndex((c) => c.fill);
  if (fill >= 0) {
    // columnWidths gave the fill column all of 10 000; its natural width is its content's
    w[fill] = Math.max(width(cols[fill]?.title ?? ""), ...rowList(st.spec).map((r) => width(r.cells[cols[fill]?.id ?? ""] ?? "")));
  }
  return 2 + (st.spec.multi ? 2 : 0) + w.reduce((a, b) => a + b, 0) + 2 * Math.max(0, cols.length - 1);
}

function cellsRow(r: TableRow, st: TableState, t: Theme, widths: number[], marked: boolean): Row {
  const k = t.tokens;
  const hl = r.disabled ? k.dim : r.hl ? tokenColor(t, r.hl) : k.label;
  const meaning = !r.disabled && MEANING.includes(r.hl ?? "");
  const segs: Seg[] = [{ t: "  " }];
  if (st.spec.multi) segs.push(marked ? { t: "● ", fg: k.ok, meaning: true } : { t: "  " });
  st.spec.columns.forEach((c, i) => {
    if (i > 0) segs.push({ t: "  " });
    segs.push({ t: align(r.cells[c.id] ?? "", widths[i] as number, c.align), fg: hl, meaning });
  });
  return segs;
}

export function render(st: TableState, size: Size, theme: Theme): TableView {
  const k = theme.tokens;
  const bg = bgOf(theme);
  const status = searchStatus(st.nav, theme, size.w);
  const bodyH = Math.max(1, size.h - 1 - (status ? 1 : 0));
  const list = sorted(st.spec, st.sort);
  const lead = 2 + (st.spec.multi ? 2 : 0);
  const widths = columnWidths(st.spec.columns, rowList(st.spec), Math.max(4, size.w - lead), st.sort?.column);

  const head: Seg[] = [{ t: " ".repeat(lead) }];
  st.spec.columns.forEach((c, i) => {
    if (i > 0) head.push({ t: "  " });
    const on = st.sort?.column === c.id;
    const arrow = on && st.sort ? ARROW[st.sort.dir] : "";
    const w = widths[i] as number;
    const text = arrow ? `${clip(c.title, Math.max(1, w - 2))} ${arrow}` : c.title;
    head.push({ t: align(text, w, c.align), fg: on ? k.key : k.desc, bold: true });
  });

  let lines: Row[];
  let ids: (string | undefined)[];
  if (st.spec.rows === "loading") {
    lines = [noteRow("Loading…", theme)];
    ids = [undefined];
  } else if (list.length === 0) {
    lines = [noteRow(st.spec.empty ?? "No rows", theme)];
    ids = [undefined];
  } else {
    lines = list.map((r) => bandRow(cellsRow(r, st, theme, widths, st.marked.includes(r.id)), r.id === st.cursor, size.w, theme));
    ids = list.map((r) => r.id);
  }
  const cursorLine = Math.max(0, ids.indexOf(st.cursor));
  const { rows: body, top } = scrolled(lines, cursorLine, bodyH, size.w, theme);
  const rows = [fit(head, size.w, bg), ...body];
  const screenIds: (string | undefined)[] = [undefined, ...Array.from({ length: bodyH }, (_, i) => ids[top + i])];
  if (status) {
    rows.push(status);
    screenIds.push(undefined);
  }
  return { rows, ids: screenIds, widths };
}

export const frameText = (st: TableState, size: Size, theme: Theme): string =>
  render(st, size, theme)
    .rows.map((r) => r.map((s) => s.t).join(""))
    .join("\n");
