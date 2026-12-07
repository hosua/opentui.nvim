// Tree state and its pure reducer: nested rows, expand and collapse, children that load on demand
// (`expand` asks Lua, a `children` patch answers), the cursor on a node id, marks and search.
// No React, no I/O.
import { initNav, type Nav } from "../../nav.ts";
import { eventOf, flatBinds, flatNav, isNavKey, keepCursor, liveMarks, markRange, rangeBetween, userEvent } from "../flat.ts";
import type { PreviewSpec } from "../preview/model.ts";
import { type Bind, foldBind, type KeySpec } from "../section_list/keytable.ts";
import type { Effect } from "../section_list/model.ts";

export interface TreeNode {
  id: string;
  label: string;
  hint?: string;
  hl?: string;
  marked?: boolean;
  disabled?: boolean;
  kind?: string;
  children?: TreeNode[];
  /** Children are fetched when the node is first opened (`expand` event). */
  lazy?: boolean;
  expanded?: boolean;
}
export interface TreeSpec {
  kind: "tree";
  id: string;
  title?: string;
  rows: TreeNode[] | "loading";
  multi?: boolean;
  free_keys?: string[];
  search?: boolean;
  esc?: "close";
  empty?: string;
  keys?: KeySpec[];
  preview?: PreviewSpec;
  /** What ⏎ on a row does in the legend (`load`); default `select`. */
  select_desc?: string;
  /** False when Lua has no `on_select`: the legend does not list ⏎ on a row. */
  has_on_select?: boolean;
}

export interface TreeState {
  spec: TreeSpec;
  expanded: Record<string, boolean>;
  /** Nodes waiting for their children. */
  loading: Record<string, boolean>;
  /** Nodes whose children failed to load: the message. */
  errors: Record<string, string>;
  cursor?: string;
  marked: string[];
  /** The node a visual range (`V`) started on; the range runs from it to the cursor. */
  range?: string;
  nav: Nav;
  z: boolean;
  page: number;
}

export type TreeAction =
  | { type: "key"; key: string }
  | { type: "click"; row: string; select?: boolean; fold?: boolean }
  | { type: "size"; size: { w: number; h: number } }
  | { type: "patch"; ops: { path: string; value: unknown }[] };

export interface Vis {
  node: TreeNode;
  depth: number;
  parent?: string;
  expandable: boolean;
  open: boolean;
}
/** A line under a node that is not a stop: its children are loading, failed, or there are none. */
export interface Note {
  note: "loading" | "error" | "empty";
  depth: number;
  text: string;
}

export const rootsOf = (spec: TreeSpec): TreeNode[] => (Array.isArray(spec.rows) ? spec.rows : []);
export const isExpandable = (n: TreeNode): boolean => n.children !== undefined || n.lazy === true;

/** Every line of the tree in order: nodes (stops) and the notes under them. */
export function lines(st: TreeState): (Vis | Note)[] {
  const out: (Vis | Note)[] = [];
  const walk = (nodes: readonly TreeNode[], depth: number, parent?: string) => {
    for (const n of nodes) {
      const expandable = isExpandable(n);
      const open = expandable && st.expanded[n.id] === true;
      out.push({ node: n, depth, parent, expandable, open });
      if (!open) continue;
      if (st.loading[n.id]) out.push({ note: "loading", depth: depth + 1, text: "Loading…" });
      else if (st.errors[n.id] && !n.children) out.push({ note: "error", depth: depth + 1, text: st.errors[n.id] as string });
      else if (n.children && n.children.length === 0) out.push({ note: "empty", depth: depth + 1, text: "Nothing here" });
      else if (n.children) walk(n.children, depth + 1, n.id);
    }
  };
  walk(rootsOf(st.spec), 0);
  return out;
}

export const stops = (st: TreeState): Vis[] => lines(st).filter((l): l is Vis => "node" in l);

export const SEARCH_ROW = (v: Vis): string => [v.node.label, v.node.hint].filter(Boolean).join(" ");

const bindsOf = (spec: TreeSpec): Bind[] => [
  { label: "J/K", desc: "top level", priority: 4, keys: { J: "root-next", K: "root-prev", "S-down": "root-next", "S-up": "root-prev" } },
  { label: "l/h", desc: "open/close", priority: 3, keys: { l: "open", h: "close" } },
  foldBind(spec),
  { label: "zR/zM", desc: "all", priority: 5, keys: { zR: "open-all", zM: "close-all" } },
];
/** ⏎ opens a branch, so it is listed when something can open, or Lua has an on_select. */
const anyExpandable = (nodes: readonly TreeNode[]): boolean => nodes.some((n) => isExpandable(n) || anyExpandable(n.children ?? []));
export const bindings = (spec: TreeSpec, hasQuery: boolean, ranging = false) =>
  flatBinds(
    { ...spec, has_on_select: spec.has_on_select !== false || anyExpandable(rootsOf(spec)) },
    hasQuery,
    bindsOf(spec),
    "open",
    ranging,
  );
export const legendBindings = (st: TreeState) => bindings(st.spec, st.nav.query !== "", st.range !== undefined);

function initExpanded(nodes: readonly TreeNode[], into: Record<string, boolean>) {
  for (const n of nodes) {
    // A lazy node cannot start open: it has nothing to show until it is asked for.
    if (n.expanded && n.children !== undefined) into[n.id] = true;
    if (n.children) initExpanded(n.children, into);
  }
}
function collectMarks(nodes: readonly TreeNode[], into: string[]) {
  for (const n of nodes) {
    if (n.marked) into.push(n.id);
    if (n.children) collectMarks(n.children, into);
  }
}

export function initState(spec: TreeSpec, page = 20): TreeState {
  const expanded: Record<string, boolean> = {};
  const marked: string[] = [];
  initExpanded(rootsOf(spec), expanded);
  collectMarks(rootsOf(spec), marked);
  const st: TreeState = { spec, expanded, loading: {}, errors: {}, marked, nav: initNav(), z: false, page };
  return { ...st, cursor: stops(st)[0]?.node.id };
}

const ids = (st: TreeState): string[] => stops(st).map((v) => v.node.id);
const vis = (st: TreeState, id: string | undefined) => stops(st).find((v) => v.node.id === id);
type R = { st: TreeState; effects: Effect[] };

function open(st: TreeState, id: string): R {
  const v = vis(st, id);
  if (!v?.expandable || v.open) return { st, effects: [] };
  const expanded = { ...st.expanded, [id]: true };
  if (v.node.lazy && v.node.children === undefined && !st.loading[id]) {
    const errors = { ...st.errors };
    delete errors[id];
    const next = { ...st, expanded, loading: { ...st.loading, [id]: true }, errors };
    return { st: next, effects: [{ type: "event", event: { ...eventOf("expand", next), row: id } }] };
  }
  return { st: { ...st, expanded }, effects: [] };
}

function close(st: TreeState, id: string): TreeState {
  if (!st.expanded[id]) return st;
  const expanded = { ...st.expanded };
  delete expanded[id];
  // Closing from inside the node puts the cursor on it, so it never points at a hidden row.
  return { ...st, expanded };
}

/** Make `st.cursor` a visible stop again after a fold. */
function settle(st: TreeState): TreeState {
  const list = ids(st);
  if (st.cursor !== undefined && list.includes(st.cursor)) return st;
  // Walk up to the nearest visible ancestor.
  let at = st.cursor;
  const parentOf = new Map<string, string | undefined>();
  const walk = (nodes: readonly TreeNode[], parent?: string) => {
    for (const n of nodes) {
      parentOf.set(n.id, parent);
      if (n.children) walk(n.children, n.id);
    }
  };
  walk(rootsOf(st.spec));
  while (at !== undefined && !list.includes(at)) at = parentOf.get(at);
  return { ...st, cursor: at ?? list[0] };
}

function setAll(st: TreeState, openAll: boolean): R {
  if (!openAll) return { st: settle({ ...st, expanded: {} }), effects: [] };
  const expanded: Record<string, boolean> = { ...st.expanded };
  const walk = (nodes: readonly TreeNode[]) => {
    for (const n of nodes) {
      // Only what is already loaded opens; zR never fetches the whole world.
      if (n.children !== undefined) {
        expanded[n.id] = true;
        walk(n.children);
      }
    }
  };
  walk(rootsOf(st.spec));
  return { st: { ...st, expanded }, effects: [] };
}

function toggleMark(st: TreeState): R {
  const v = vis(st, st.cursor);
  if (!v || !st.spec.multi || v.node.disabled) return { st, effects: [] };
  const id = v.node.id;
  const marked = st.marked.includes(id) ? st.marked.filter((m) => m !== id) : [...st.marked, id];
  const next = { ...st, marked };
  return { st: next, effects: userEvent("marks", next) };
}

/** `V` starts a range at the cursor; `V` or space again marks every node from there to the cursor. */
function markNodes(st: TreeState): R {
  if (st.range === undefined) return toggleMark(st);
  const rows = rangeBetween(ids(st), st.range, st.cursor).filter((id) => !vis(st, id)?.node.disabled);
  const next = { ...st, marked: markRange(st.marked, rows), range: undefined };
  return { st: next, effects: userEvent("marks", next) };
}

/** ⏎: a branch folds, a leaf is selected. */
function enter(st: TreeState): R {
  const v = vis(st, st.cursor);
  if (!v || v.node.disabled) return { st, effects: [] };
  if (v.expandable) return v.open ? { st: settle(close(st, v.node.id)), effects: [] } : open(st, v.node.id);
  return { st, effects: userEvent("select", st) };
}

function applyNav(st: TreeState, key: string): R {
  const list = stops(st);
  const r = flatNav(
    st.nav,
    st.page,
    list.map((v) => v.node.id),
    st.cursor,
    key,
    (id) => {
      const v = list.find((x) => x.node.id === id);
      return v ? SEARCH_ROW(v) : "";
    },
  );
  const next: TreeState = { ...st, nav: r.nav, cursor: r.cursor, z: false };
  if (r.action === "quit") return { st: next, effects: [{ type: "quit" }] };
  if (r.action === "select") return enter(next);
  return { st: next, effects: [] };
}

function rootJump(st: TreeState, dir: 1 | -1): TreeState {
  const list = stops(st);
  const here = Math.max(
    0,
    list.findIndex((v) => v.node.id === st.cursor),
  );
  // From inside a subtree "previous" first goes to the top of the current root.
  const roots = list.map((v, i) => ({ v, i })).filter((x) => x.v.depth === 0);
  const target = dir === 1 ? roots.find((x) => x.i > here) : [...roots].reverse().find((x) => x.i < here);
  return target ? { ...st, cursor: target.v.node.id } : st;
}

function run(st: TreeState, act: string): R {
  const base = { ...st, nav: { ...st.nav, count: "", pending: "" } };
  const v = vis(base, base.cursor);
  switch (act) {
    case "root-next":
      return { st: rootJump(base, 1), effects: [] };
    case "root-prev":
      return { st: rootJump(base, -1), effects: [] };
    case "open": {
      if (!v) return { st: base, effects: [] };
      if (v.expandable && !v.open) return open(base, v.node.id);
      // Already open: step into the first child.
      const list = stops(base);
      const i = list.findIndex((x) => x.node.id === v.node.id);
      const child = list[i + 1];
      return { st: v.open && child && child.parent === v.node.id ? { ...base, cursor: child.node.id } : base, effects: [] };
    }
    case "close": {
      if (!v) return { st: base, effects: [] };
      if (v.open) return { st: settle(close(base, v.node.id)), effects: [] };
      return { st: v.parent ? { ...base, cursor: v.parent } : base, effects: [] };
    }
    case "fold":
      if (!v?.expandable) return { st: base, effects: [] };
      return v.open ? { st: settle(close(base, v.node.id)), effects: [] } : open(base, v.node.id);
    case "open-all":
      return setAll(base, true);
    case "close-all":
      return setAll(base, false);
    case "esc-close":
      return { st: base, effects: [{ type: "quit" }] };
    case "mark":
      return markNodes(base);
    case "range":
      if (!base.spec.multi) return { st: base, effects: [] };
      return base.range === undefined ? { st: { ...base, range: base.cursor }, effects: [] } : markNodes(base);
    case "range-cancel":
      return { st: { ...base, range: undefined }, effects: [] };
    case "clear":
      return { st: { ...base, nav: { ...base.nav, query: "", notFound: false } }, effects: [] };
    default:
      if (act.startsWith("user:")) return { st: base, effects: userEvent(act.slice(5), base) };
      return { st: base, effects: [] };
  }
}

function key(st: TreeState, k: string): R {
  const none: R = { st, effects: [] };
  if (st.nav.searching) return applyNav(st, k);
  const b = legendBindings(st);
  if (st.z) {
    const act = b.keys[`z${k}`];
    const base = { ...st, z: false };
    return act ? run(base, act) : { st: base, effects: [] };
  }
  if (k === "z") return { st: { ...st, z: true, nav: { ...st.nav, count: "", pending: "" } }, effects: [] };
  if (k === "down") return applyNav(st, "j");
  if (k === "up") return applyNav(st, "k");
  if ((k === "/" || k === "n" || k === "N") && !st.spec.search) return none;
  if (st.nav.pending === "g" || isNavKey(st.spec, k) || /^[0-9]$/.test(k)) return applyNav(st, k);
  const act = b.keys[k];
  return act ? run(st, act) : none;
}

function setChildren(nodes: readonly TreeNode[], parent: string, rows: TreeNode[]): TreeNode[] {
  return nodes.map((n) =>
    n.id === parent ? { ...n, children: rows } : n.children ? { ...n, children: setChildren(n.children, parent, rows) } : n,
  );
}

function allIds(nodes: readonly TreeNode[], into: string[] = []): string[] {
  for (const n of nodes) {
    into.push(n.id);
    if (n.children) allIds(n.children, into);
  }
  return into;
}

/** The ids from the roots down to `id`, or undefined when there is no such node. */
function pathTo(nodes: readonly TreeNode[], id: string, trail: string[] = []): string[] | undefined {
  for (const n of nodes) {
    if (n.id === id) return [...trail, n.id];
    const found = n.children ? pathTo(n.children, id, [...trail, n.id]) : undefined;
    if (found) return found;
  }
  return undefined;
}

function applyOps(st: TreeState, ops: { path: string; value: unknown }[]): TreeState {
  let cur = st;
  let goto: string | undefined;
  const before = ids(st);
  for (const op of ops) {
    if (op.path === "title" && typeof op.value === "string") cur = { ...cur, spec: { ...cur.spec, title: op.value } };
    else if (op.path === "marks" && Array.isArray(op.value))
      cur = { ...cur, marked: op.value.filter((v): v is string => typeof v === "string") };
    else if (op.path === "cursor" && typeof op.value === "string") goto = op.value;
    else if (op.path === "empty") cur = { ...cur, spec: { ...cur.spec, empty: typeof op.value === "string" ? op.value : undefined } };
    else if (op.path === "rows" && (Array.isArray(op.value) || op.value === "loading"))
      cur = { ...cur, spec: { ...cur.spec, rows: op.value as TreeNode[] | "loading" } };
    else if (op.path === "children" && op.value && typeof op.value === "object") {
      const v = op.value as { parent?: string; rows?: TreeNode[]; error?: string };
      if (typeof v.parent !== "string") continue;
      const loading = { ...cur.loading };
      delete loading[v.parent];
      const errors = { ...cur.errors };
      if (Array.isArray(v.rows)) {
        delete errors[v.parent];
        cur = { ...cur, loading, errors, spec: { ...cur.spec, rows: setChildren(rootsOf(cur.spec), v.parent, v.rows) } };
        // New children may themselves start open.
        const inner: Record<string, boolean> = {};
        initExpanded(v.rows, inner);
        cur = { ...cur, expanded: { ...cur.expanded, ...inner } };
      } else {
        errors[v.parent] = typeof v.error === "string" ? v.error : "Could not load";
        cur = { ...cur, loading, errors };
      }
    }
  }
  // `cursor` (h:select) opens the branches above the node so it can be stood on.
  const trail = goto === undefined ? undefined : pathTo(rootsOf(cur.spec), goto);
  if (trail) {
    const expanded = { ...cur.expanded };
    for (const id of trail.slice(0, -1)) expanded[id] = true;
    cur = { ...cur, expanded };
  }
  const after = ids(cur);
  const list = allIds(rootsOf(cur.spec));
  const cursor = trail && after.includes(goto as string) ? goto : keepCursor(before, after, st.cursor);
  const range = st.range !== undefined && list.includes(st.range) ? st.range : undefined;
  return settle({ ...cur, cursor, range, marked: liveMarks(cur.marked, list) });
}

export function reduce(st: TreeState, action: TreeAction): { state: TreeState; effects: Effect[] } {
  switch (action.type) {
    case "key": {
      const r = key(st, action.key);
      return { state: r.st, effects: r.effects };
    }
    case "click": {
      const moved: TreeState = { ...st, cursor: action.row, z: false };
      if (action.fold) {
        const v = vis(moved, action.row);
        if (v?.expandable) {
          const r = v.open ? { st: settle(close(moved, action.row)), effects: [] as Effect[] } : open(moved, action.row);
          return { state: r.st, effects: r.effects };
        }
      }
      if (!action.select) return { state: moved, effects: [] };
      const r = enter(moved);
      return { state: r.st, effects: r.effects };
    }
    case "size":
      return { state: { ...st, page: Math.max(1, action.size.h) }, effects: [] };
    case "patch":
      return { state: applyOps(st, action.ops), effects: [] };
  }
}
