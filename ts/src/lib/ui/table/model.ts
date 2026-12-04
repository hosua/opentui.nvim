// Table state and its pure reducer: rows in columns, the cursor on a row id, marks, search and a
// sort the user cycles with `s`. No React, no I/O. The key table (flat.ts) says which key does what.
import { initNav, type Nav } from "../../nav.ts";
import { flatBinds, flatNav, isNavKey, keepCursor, liveMarks, userEvent } from "../flat.ts";
import type { PreviewSpec } from "../preview/model.ts";
import type { Bind, KeySpec } from "../section_list/keytable.ts";
import type { Effect, IntroLine } from "../section_list/model.ts";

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
  /** A meaning (`danger`, `warn`, `ok`, `info`, or a text token) for single cells, by column id; the rest of the row keeps `hl`. */
  cell_hl?: Record<string, string>;
  marked?: boolean;
  disabled?: boolean;
  kind?: string;
  /** Rows folded under this one (a tree table). They are sorted among themselves and drawn indented. */
  children?: TableRow[];
  /** A row with children starts open. */
  expanded?: boolean;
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
  free_keys?: string[];
  search?: boolean;
  esc?: "close";
  /** Shown when there are no rows (default "No rows"). A patch (`empty`) replaces it. */
  empty?: string;
  /** Lines above the header (plain, or styled segments as a list's intro). A patch (`intro`) replaces them. */
  intro?: IntroLine[];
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
  /** `S` with no sort: the plugin's own order, reversed. */
  reverse: boolean;
  /** Open rows (a tree table). */
  expanded: Record<string, boolean>;
  /** Waiting for the second key of za, zR, zM. */
  z: boolean;
  page: number;
}

export type TableAction =
  | { type: "key"; key: string }
  | { type: "click"; row: string; select?: boolean; fold?: boolean }
  | { type: "size"; size: { w: number; h: number } }
  | { type: "patch"; ops: { path: string; value: unknown }[] };

/** Every row of the table, children included, in the plugin's order. */
export function rowList(spec: TableSpec): TableRow[] {
  if (!Array.isArray(spec.rows)) return [];
  if (!spec.rows.some((r) => r.children)) return spec.rows;
  const out: TableRow[] = [];
  const walk = (rows: readonly TableRow[]) => {
    for (const r of rows) {
      out.push(r);
      if (r.children) walk(r.children);
    }
  };
  walk(spec.rows);
  return out;
}

/** Depth of every row that has one below the top level (a tree table). */
export function depths(spec: TableSpec): Map<string, number> {
  const out = new Map<string, number>();
  const walk = (rows: readonly TableRow[], d: number) => {
    for (const r of rows) {
      out.set(r.id, d);
      if (r.children) walk(r.children, d + 1);
    }
  };
  if (Array.isArray(spec.rows)) walk(spec.rows, 0);
  return out;
}

/** Does any row fold? (Only a top-level row can be the first with children.) */
export const isTree = (spec: TableSpec): boolean => Array.isArray(spec.rows) && spec.rows.some((r) => r.children !== undefined);

const num = (v: string | number | undefined): number | undefined => {
  if (typeof v === "number") return v;
  if (typeof v !== "string" || v.trim() === "") return undefined;
  const n = Number(v.replace(/,/g, ""));
  return Number.isNaN(n) ? undefined : n;
};

/** One sibling list in display order: the plugin's order, or sorted (stable) by the chosen column, or reversed. */
function order(rows: readonly TableRow[], sort: SortState | undefined, reverse = false): TableRow[] {
  if (!sort) return reverse ? [...rows].reverse() : [...rows];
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

/** The top-level rows in display order. (A tree table's children are ordered the same way by `visible`.) */
export const sorted = (spec: TableSpec, sort: SortState | undefined, reverse = false): TableRow[] =>
  order(Array.isArray(spec.rows) ? spec.rows : [], sort, reverse);

/** A row as it is on screen. */
export interface Vis {
  row: TableRow;
  depth: number;
  parent?: string;
  /** Has rows to fold. */
  kids: boolean;
  open: boolean;
}

/** The rows on screen in order: siblings sorted within their parent (tree order kept), open rows followed by their children. */
export function visible(st: Pick<TableState, "spec" | "sort" | "reverse" | "expanded">): Vis[] {
  const out: Vis[] = [];
  const walk = (rows: readonly TableRow[], depth: number, parent?: string) => {
    for (const r of order(rows, st.sort, st.reverse)) {
      const kids = r.children !== undefined && r.children.length > 0;
      const open = kids && st.expanded[r.id] === true;
      out.push({ row: r, depth, parent, kids, open });
      if (open) walk(r.children as TableRow[], depth + 1, r.id);
    }
  };
  if (Array.isArray(st.spec.rows)) walk(st.spec.rows, 0);
  return out;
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
export const REVERSE_BIND: Bind = { label: "S", desc: "reverse", priority: 6, keys: { S: "reverse" } };
const FOLD_BINDS: Bind[] = [
  { label: "l/h", desc: "open/close", priority: 3, keys: { l: "open", h: "close" } },
  { label: "tab/za", desc: "fold", priority: 4, keys: { tab: "fold", za: "fold" } },
  { label: "zR/zM", desc: "all", priority: 5, keys: { zR: "open-all", zM: "close-all" } },
];

/** The keys a table binds: `s` sorts, `S` reverses, and a table whose rows fold has the tree's fold keys. */
export const bindings = (spec: TableSpec, hasQuery: boolean) =>
  flatBinds(spec, hasQuery, [SORT_BIND, REVERSE_BIND, ...(isTree(spec) ? FOLD_BINDS : [])]);

function initExpanded(rows: readonly TableRow[], into: Record<string, boolean>) {
  for (const r of rows) {
    if (r.expanded && r.children !== undefined) into[r.id] = true;
    if (r.children) initExpanded(r.children, into);
  }
}

export function initState(spec: TableSpec, page = 20): TableState {
  const marked = rowList(spec)
    .filter((r) => r.marked)
    .map((r) => r.id);
  const expanded: Record<string, boolean> = {};
  if (Array.isArray(spec.rows)) initExpanded(spec.rows, expanded);
  const st = { spec, marked, nav: initNav(), sort: spec.sort, reverse: false, expanded, z: false, page };
  return { ...st, cursor: visible(st)[0]?.row.id };
}

const ids = (st: TableState): string[] => visible(st).map((v) => v.row.id);
const vis = (st: TableState, id: string | undefined) => visible(st).find((v) => v.row.id === id);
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
  const next: TableState = { ...st, nav: r.nav, cursor: r.cursor, z: false };
  if (r.action === "quit") return { st: next, effects: [{ type: "quit" }] };
  if (r.action === "select") return enter(next);
  return { st: next, effects: [] };
}

/** Make `st.cursor` a visible row again after a fold: the nearest visible ancestor. */
function settle(st: TableState): TableState {
  const list = ids(st);
  if (st.cursor !== undefined && list.includes(st.cursor)) return st;
  const parentOf = new Map<string, string | undefined>();
  const walk = (rows: readonly TableRow[], parent?: string) => {
    for (const r of rows) {
      parentOf.set(r.id, parent);
      if (r.children) walk(r.children, r.id);
    }
  };
  if (Array.isArray(st.spec.rows)) walk(st.spec.rows);
  let at = st.cursor;
  while (at !== undefined && !list.includes(at)) at = parentOf.get(at);
  return { ...st, cursor: at ?? list[0] };
}

function setOpen(st: TableState, id: string, open: boolean): TableState {
  const expanded = { ...st.expanded };
  if (open) expanded[id] = true;
  else delete expanded[id];
  return settle({ ...st, expanded });
}

function setAll(st: TableState, open: boolean): TableState {
  const expanded: Record<string, boolean> = {};
  if (open) for (const r of rowList(st.spec)) if (r.children && r.children.length > 0) expanded[r.id] = true;
  return settle({ ...st, expanded });
}

function key(st: TableState, k: string): { st: TableState; effects: Effect[] } {
  const none = { st, effects: [] as Effect[] };
  if (st.nav.searching) return applyNav(st, k);
  const b = bindings(st.spec, st.nav.query !== "");
  if (st.z) {
    const act = b.keys[`z${k}`];
    const base = { ...st, z: false };
    return act ? run(base, act) : { st: base, effects: [] };
  }
  if (k === "z" && isTree(st.spec)) return { st: { ...st, z: true, nav: { ...st.nav, count: "", pending: "" } }, effects: [] };
  if (k === "down") return applyNav(st, "j");
  if (k === "up") return applyNav(st, "k");
  if ((k === "/" || k === "n" || k === "N") && !st.spec.search) return none;
  if (st.nav.pending === "g" || isNavKey(st.spec, k) || /^[0-9]$/.test(k)) return applyNav(st, k);
  const act = b.keys[k];
  return act ? run(st, act) : none;
}

function run(st: TableState, act: string): { st: TableState; effects: Effect[] } {
  const base = { ...st, nav: { ...st.nav, count: "", pending: "" } };
  const v = vis(base, base.cursor);
  switch (act) {
    case "sort": {
      // `s` starts again from the sort it names; a reversed plugin order is dropped
      const sort = nextSort(st.spec.columns, st.sort);
      return { st: { ...base, sort, reverse: false }, effects: [] };
    }
    case "reverse": {
      // with a sort the direction flips; without one the plugin's own order is read backwards
      if (base.sort)
        return { st: { ...base, sort: { column: base.sort.column, dir: base.sort.dir === "asc" ? "desc" : "asc" } }, effects: [] };
      return { st: { ...base, reverse: !base.reverse }, effects: [] };
    }
    case "open": {
      if (!v) return { st: base, effects: [] };
      if (v.kids && !v.open) return { st: setOpen(base, v.row.id, true), effects: [] };
      // already open: step into the first child
      const list = visible(base);
      const child = list[list.findIndex((x) => x.row.id === v.row.id) + 1];
      return { st: v.open && child?.parent === v.row.id ? { ...base, cursor: child.row.id } : base, effects: [] };
    }
    case "close": {
      if (!v) return { st: base, effects: [] };
      if (v.open) return { st: setOpen(base, v.row.id, false), effects: [] };
      return { st: v.parent ? { ...base, cursor: v.parent } : base, effects: [] };
    }
    case "fold":
      if (!v?.kids) return { st: base, effects: [] };
      return { st: setOpen(base, v.row.id, !v.open), effects: [] };
    case "open-all":
      return { st: setAll(base, true), effects: [] };
    case "close-all":
      return { st: setAll(base, false), effects: [] };
    case "esc-close":
      return { st: base, effects: [{ type: "quit" }] };
    case "mark":
      return toggleMark(base);
    case "clear":
      return { st: { ...base, nav: { ...base.nav, query: "", notFound: false } }, effects: [] };
    default:
      if (act.startsWith("user:")) return { st: base, effects: userEvent(act.slice(5), base) };
      return { st: base, effects: [] };
  }
}

function applyOps(st: TableState, ops: { path: string; value: unknown }[]): TableState {
  let spec = st.spec;
  let marked = st.marked;
  let sort = st.sort;
  let reverse = st.reverse;
  let goto: string | undefined;
  const before = ids(st);
  for (const op of ops) {
    if (op.path === "title" && typeof op.value === "string") spec = { ...spec, title: op.value };
    else if (op.path === "marks" && Array.isArray(op.value)) marked = op.value.filter((v): v is string => typeof v === "string");
    else if (op.path === "rows" && (Array.isArray(op.value) || op.value === "loading"))
      spec = { ...spec, rows: op.value as TableRow[] | "loading" };
    else if (op.path === "cursor" && typeof op.value === "string") goto = op.value;
    else if (op.path === "sort") {
      sort = op.value && typeof op.value === "object" ? (op.value as SortState) : undefined;
      reverse = false;
    } else if (op.path === "empty") spec = { ...spec, empty: typeof op.value === "string" ? op.value : undefined };
    else if (op.path === "intro") spec = { ...spec, intro: Array.isArray(op.value) ? (op.value as IntroLine[]) : undefined };
  }
  // rows that start open in new rows open; rows that were open stay open
  const expanded = { ...st.expanded };
  if (Array.isArray(spec.rows) && spec.rows !== st.spec.rows) initExpanded(spec.rows, expanded);
  let next: TableState = { ...st, spec, sort, reverse, expanded };
  // `cursor` (h:select) opens the rows above the row so it can be stood on
  if (goto !== undefined) {
    const trail = pathTo(spec.rows, goto);
    if (trail) {
      const open = { ...next.expanded };
      for (const id of trail.slice(0, -1)) open[id] = true;
      next = { ...next, expanded: open };
    }
  }
  const after = ids(next);
  const cursor = goto !== undefined && after.includes(goto) ? goto : keepCursor(before, after, st.cursor);
  return settle({
    ...next,
    cursor,
    marked: liveMarks(
      marked,
      rowList(spec).map((r) => r.id),
    ),
  });
}

/** The ids from the top down to `id`, or undefined when there is no such row. */
function pathTo(rows: TableSpec["rows"], id: string, trail: string[] = []): string[] | undefined {
  if (!Array.isArray(rows)) return undefined;
  for (const r of rows) {
    if (r.id === id) return [...trail, r.id];
    const found = r.children ? pathTo(r.children, id, [...trail, r.id]) : undefined;
    if (found) return found;
  }
  return undefined;
}

export function reduce(st: TableState, action: TableAction): { state: TableState; effects: Effect[] } {
  switch (action.type) {
    case "key": {
      const r = key(st, action.key);
      return { state: r.st, effects: r.effects };
    }
    case "click": {
      const moved = { ...st, cursor: action.row, z: false };
      if (action.fold) {
        const v = vis(moved, action.row);
        if (v?.kids) return { state: setOpen(moved, action.row, !v.open), effects: [] };
      }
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
