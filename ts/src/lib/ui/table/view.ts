// Table as rows: a header with the sort arrow, then one row per entry, the cursor as a band.
// Pure; frame tests assert on it.
import type { Size } from "../../layout.ts";
import { clip, fit, pad, type Row, type Seg, width } from "../../rows.ts";
import { type Theme, tokenColor } from "../../theme.ts";
import { bandRow, bgOf } from "../common.ts";
import { rangeBetween } from "../flat.ts";
import { filterStatus, noteRow, scrolled, searchStatus } from "../flat_view.ts";
import { wrapIntro } from "../section_list/intro.ts";
import {
  type ColumnSpec,
  depths,
  filterCounts,
  filterText,
  isFilter,
  isTree,
  rowList,
  type TableRow,
  type TableState,
  type Vis,
  visible,
} from "./model.ts";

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
export function columnWidths(
  cols: readonly ColumnSpec[],
  rows: readonly TableRow[],
  avail: number,
  sortCol: string | undefined,
  /** Cells the first column spends on the fold marks and indent of a tree table. */
  indent = 0,
): number[] {
  const want = cols.map((c, i) => {
    if (c.width !== undefined) return c.width;
    const head = width(c.title) + (sortCol === c.id ? 2 : 0);
    const extra = i === 0 ? indent : 0;
    return Math.min(
      c.fill ? Number.POSITIVE_INFINITY : 40 + extra,
      extra + Math.max(head - extra, ...rows.map((r) => width(r.cells[c.id] ?? ""))),
    );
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

/** Cells the first column needs for the chevron and the indent of the deepest row; 0 in a flat table. */
export function indentOf(st: TableState): number {
  if (!isTree(st.spec)) return 0;
  return 2 + 2 * Math.max(0, ...depths(st.spec).values());
}

/** The width the table wants: every column at its content width, the fill column included. */
export function naturalWidth(st: TableState): number {
  const cols = st.spec.columns;
  const w = columnWidths(cols, rowList(st.spec), 10_000, st.sort?.column, indentOf(st));
  const fill = cols.findIndex((c) => c.fill);
  if (fill >= 0) {
    // columnWidths gave the fill column all of 10 000; its natural width is its content's
    w[fill] = Math.max(width(cols[fill]?.title ?? ""), ...rowList(st.spec).map((r) => width(r.cells[cols[fill]?.id ?? ""] ?? "")));
  }
  return 2 + (st.spec.multi ? 2 : 0) + w.reduce((a, b) => a + b, 0) + 2 * Math.max(0, cols.length - 1);
}

function cellsRow(v: Vis, st: TableState, t: Theme, widths: number[], marked: boolean, tree: boolean, ranged = false): Row {
  const k = t.tokens;
  const r = v.row;
  const hl = r.disabled ? k.dim : r.hl ? tokenColor(t, r.hl) : k.label;
  const meaning = !r.disabled && MEANING.includes(r.hl ?? "");
  const segs: Seg[] = [{ t: "  " }];
  if (st.spec.multi) segs.push(marked ? { t: "● ", fg: k.ok, meaning: true } : ranged ? { t: "○ ", fg: k.key, bold: true } : { t: "  " });
  st.spec.columns.forEach((c, i) => {
    if (i > 0) segs.push({ t: "  " });
    // a cell of its own meaning keeps it, whatever the row says (a disabled row is dim all over)
    const own = r.disabled ? undefined : r.cell_hl?.[c.id];
    const text = r.cells[c.id] ?? "";
    let w = widths[i] as number;
    if (i === 0 && tree) {
      // indent, then a chevron where the row folds; the label gets what is left
      const lead = "  ".repeat(v.depth) + (v.kids ? `${v.open ? "▾" : "▸"} ` : "  ");
      segs.push({ t: lead, fg: k.section });
      w = Math.max(1, w - width(lead));
    }
    segs.push({
      t: align(text, w, c.align),
      fg: own ? tokenColor(t, own) : hl,
      meaning: own ? MEANING.includes(own) : meaning,
    });
  });
  return segs;
}

export function render(st: TableState, size: Size, theme: Theme): TableView {
  const k = theme.tokens;
  const bg = bgOf(theme);
  const counts = filterCounts(st);
  const status = isFilter(st.spec) ? filterStatus(st.nav, counts.shown, counts.total, theme, size.w) : searchStatus(st.nav, theme, size.w);
  // the intro keeps at least three rows of table under the header
  const introRows: Row[] = (st.spec.intro ? wrapIntro(st.spec.intro, size.w, 2) : [])
    .slice(0, Math.max(0, size.h - 1 - (status ? 1 : 0) - 3))
    .map((segs) => [{ t: "  " }, ...segs.map((x) => ({ t: x.t, fg: x.hl ? tokenColor(theme, x.hl, "desc") : k.desc }))]);
  const bodyH = Math.max(1, size.h - 1 - introRows.length - (status ? 1 : 0));
  const list = visible(st);
  const tree = isTree(st.spec);
  const lead = 2 + (st.spec.multi ? 2 : 0);
  const widths = columnWidths(st.spec.columns, rowList(st.spec), Math.max(4, size.w - lead), st.sort?.column, indentOf(st));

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
    lines = [noteRow(filterText(st) !== "" ? "No matches" : (st.spec.empty ?? "No rows"), theme)];
    ids = [undefined];
  } else {
    const ranged = new Set(
      rangeBetween(
        list.map((v) => v.row.id),
        st.range,
        st.cursor,
      ),
    );
    lines = list.map((v) =>
      bandRow(
        cellsRow(v, st, theme, widths, st.marked.includes(v.row.id), tree, ranged.has(v.row.id)),
        v.row.id === st.cursor,
        size.w,
        theme,
      ),
    );
    ids = list.map((v) => v.row.id);
  }
  const cursorLine = Math.max(0, ids.indexOf(st.cursor));
  const { rows: body, top } = scrolled(lines, cursorLine, bodyH, size.w, theme);
  const rows = [...introRows.map((r) => fit(r, size.w, bg)), fit(head, size.w, bg), ...body];
  const screenIds: (string | undefined)[] = [
    ...introRows.map(() => undefined),
    undefined,
    ...Array.from({ length: bodyH }, (_, i) => ids[top + i]),
  ];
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
