// Table state and its pure reducer: rows in columns, the cursor on a row id, marks, search and a
// sort the user cycles with `s`. No React, no I/O. The key table (flat.ts) says which key does what.
import { initNav, type Nav } from "../../nav.ts";
import { flatBinds, flatNav, keepCursor, liveMarks, NAV_KEYS, userEvent } from "../flat.ts";
import type { PreviewSpec } from "../preview/model.ts";
import type { Bind, KeySpec } from "../section_list/keytable.ts";
import type { Effect } from "../section_list/model.ts";

export interface ColumnSpec {
  id: string;
  title: string;
  /** Cells wide; absent = as wide as the content (shrunk first when the window is narrow). */
  width?: number;
  align?: "left" | "right" | "center";
  /** False keeps the column out of the `s` cycle. */
  sort?: boolean;
  /** Takes the width the other columns leave, however wide the window is (one column per table). */
  fill?: boolean;
}
export interface TableRow {
  id: string;
  cells: Record<string, string>;
  /** What to order by instead of the cell text (a number for "912 MB"). */
  sort?: Record<string, string | number>;
  hl?: string;
  marked?: boolean;
  disabled?: boolean;
  kind?: string;
}
export type SortState = { column: string; dir: "asc" | "desc" };
export interface TableSpec {
  kind: "table";
  id: string;
  title?: string;
  columns: ColumnSpec[];
  rows: TableRow[] | "loading";
  sort?: SortState;
  multi?: boolean;
  search?: boolean;
  esc?: "close";
  /** Shown when there are no rows (default "No rows"). */
  empty?: string;
  keys?: KeySpec[];
  preview?: PreviewSpec;
  /** What ⏎ on a row does in the legend (`load`); default `select`. */
  select_desc?: string;
  /** False when Lua has no `on_select`: the legend does not list ⏎ on a row. */
  has_on_select?: boolean;
}

export interface TableState {
  spec: TableSpec;
  cursor?: string;
  marked: string[];
  nav: Nav;
  sort?: SortState;
  page: number;
}

export type TableAction =
  | { type: "key"; key: string }
  | { type: "click"; row: string; select?: boolean }
  | { type: "size"; size: { w: number; h: number } }
  | { type: "patch"; ops: { path: string; value: unknown }[] };

export const rowList = (spec: TableSpec): TableRow[] => (Array.isArray(spec.rows) ? spec.rows : []);

const num = (v: string | number | undefined): number | undefined => {
  if (typeof v === "number") return v;
  if (typeof v !== "string" || v.trim() === "") return undefined;
  const n = Number(v.replace(/,/g, ""));
  return Number.isNaN(n) ? undefined : n;
};

/** The rows in display order: the plugin's order, or sorted (stable) by the chosen column. */
export function sorted(spec: TableSpec, sort: SortState | undefined): TableRow[] {
  const rows = rowList(spec);
  if (!sort) return rows;
  const val = (r: TableRow) => r.sort?.[sort.column] ?? r.cells[sort.column] ?? "";
  const dir = sort.dir === "asc" ? 1 : -1;
  return rows
    .map((r, i) => ({ r, i }))
    .sort((a, b) => {
      const x = val(a.r);
      const y = val(b.r);
      const nx = num(x);
      const ny = num(y);
      const c =
        nx !== undefined && ny !== undefined
          ? nx - ny
          : String(x).localeCompare(String(y), undefined, { numeric: true, sensitivity: "base" });
      return c !== 0 ? c * dir : a.i - b.i;
    })
    .map((x) => x.r);
}

/** The sort `s` moves to: each sortable column ascending then descending, then none. */
export function nextSort(cols: readonly ColumnSpec[], cur: SortState | undefined): SortState | undefined {
  const seq: SortState[] = cols
    .filter((c) => c.sort !== false)
    .flatMap((c) => [
      { column: c.id, dir: "asc" as const },
      { column: c.id, dir: "desc" as const },
    ]);
  if (seq.length === 0) return undefined;
  if (!cur) return seq[0];
  const at = seq.findIndex((s) => s.column === cur.column && s.dir === cur.dir);
  return at < 0 ? seq[0] : seq[at + 1];
}

export const rowText = (r: TableRow, cols: readonly ColumnSpec[]): string => cols.map((c) => r.cells[c.id] ?? "").join(" ");

export const SORT_BIND: Bind = { label: "s", desc: "sort", priority: 3, keys: { s: "sort" } };

export const bindings = (spec: TableSpec, hasQuery: boolean) => flatBinds(spec, hasQuery, [SORT_BIND]);

export function initState(spec: TableSpec, page = 20): TableState {
  const marked = rowList(spec)
    .filter((r) => r.marked)
    .map((r) => r.id);
  const sort = spec.sort;
  const first = sorted(spec, sort)[0];
  return { spec, cursor: first?.id, marked, nav: initNav(), sort, page };
}

const ids = (st: TableState): string[] => sorted(st.spec, st.sort).map((r) => r.id);
const find = (st: TableState, id: string | undefined) => rowList(st.spec).find((r) => r.id === id);

function toggleMark(st: TableState): { st: TableState; effects: Effect[] } {
  const row = find(st, st.cursor);
  if (!row || !st.spec.multi || row.disabled) return { st, effects: [] };
  const marked = st.marked.includes(row.id) ? st.marked.filter((m) => m !== row.id) : [...st.marked, row.id];
  const next = { ...st, marked };
  return { st: next, effects: userEvent("marks", next) };
}

function enter(st: TableState): { st: TableState; effects: Effect[] } {
  const row = find(st, st.cursor);
  if (!row || row.disabled) return { st, effects: [] };
  return { st, effects: userEvent("select", st) };
}

function applyNav(st: TableState, key: string): { st: TableState; effects: Effect[] } {
  const list = ids(st);
  const r = flatNav(st.nav, st.page, list, st.cursor, key, (id) => {
    const row = find(st, id);
    return row ? rowText(row, st.spec.columns) : "";
  });
  const next: TableState = { ...st, nav: r.nav, cursor: r.cursor };
  if (r.action === "quit") return { st: next, effects: [{ type: "quit" }] };
  if (r.action === "select") return enter(next);
  return { st: next, effects: [] };
}

function key(st: TableState, k: string): { st: TableState; effects: Effect[] } {
  const none = { st, effects: [] as Effect[] };
  if (st.nav.searching) return applyNav(st, k);
  if (k === "down") return applyNav(st, "j");
  if (k === "up") return applyNav(st, "k");
  if ((k === "/" || k === "n" || k === "N") && !st.spec.search) return none;
  if (st.nav.pending === "g" || NAV_KEYS.has(k) || /^[0-9]$/.test(k)) return applyNav(st, k);
  const act = bindings(st.spec, st.nav.query !== "").keys[k];
  const base = { ...st, nav: { ...st.nav, count: "", pending: "" } };
  switch (act) {
    case "sort": {
      const sort = nextSort(st.spec.columns, st.sort);
      return { st: { ...base, sort }, effects: [] };
    }
    case "esc-close":
      return { st: base, effects: [{ type: "quit" }] };
    case "mark":
      return toggleMark(base);
    case "clear":
      return { st: { ...base, nav: { ...base.nav, query: "", notFound: false } }, effects: [] };
    default:
      if (act?.startsWith("user:")) return { st: base, effects: userEvent(act.slice(5), base) };
      return none;
  }
}

function applyOps(st: TableState, ops: { path: string; value: unknown }[]): TableState {
  let spec = st.spec;
  let marked = st.marked;
  let sort = st.sort;
  let goto: string | undefined;
  const before = ids(st);
  for (const op of ops) {
    if (op.path === "title" && typeof op.value === "string") spec = { ...spec, title: op.value };
    else if (op.path === "marks" && Array.isArray(op.value)) marked = op.value.filter((v): v is string => typeof v === "string");
    else if (op.path === "rows" && (Array.isArray(op.value) || op.value === "loading"))
      spec = { ...spec, rows: op.value as TableRow[] | "loading" };
    else if (op.path === "cursor" && typeof op.value === "string") goto = op.value;
    else if (op.path === "sort") sort = op.value && typeof op.value === "object" ? (op.value as SortState) : undefined;
  }
  const next: TableState = { ...st, spec, sort };
  const after = ids(next);
  const cursor = goto !== undefined && after.includes(goto) ? goto : keepCursor(before, after, st.cursor);
  return { ...next, cursor, marked: liveMarks(marked, after) };
}

export function reduce(st: TableState, action: TableAction): { state: TableState; effects: Effect[] } {
  switch (action.type) {
    case "key": {
      const r = key(st, action.key);
      return { state: r.st, effects: r.effects };
    }
    case "click": {
      const moved = { ...st, cursor: action.row };
      if (!action.select) return { state: moved, effects: [] };
      const r = enter(moved);
      return { state: r.st, effects: r.effects };
    }
    case "size":
      return { state: { ...st, page: Math.max(1, action.size.h - 1) }, effects: [] };
    case "patch":
      return { state: applyOps(st, action.ops), effects: [] };
  }
}
