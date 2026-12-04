// SectionList state and its pure reducer: cursor, folds, marks, search. No React, no I/O.
// The key table (keytable.ts) says which key does what; this file does it. Navigation is
// nav.ts for what vim users expect (counts, j k gg G, the / prompt, n N) plus the section keys.
import { score } from "../../fuzzy.ts";
import { initNav, type Nav, navKey } from "../../nav.ts";
import { bindings, type KeySpec } from "./keytable.ts";

export interface RowSpec {
  id: string;
  label: string;
  hint?: string;
  hl?: string;
  mode?: string;
  lhs?: string;
  marked?: boolean;
  disabled?: boolean;
  kind?: string;
}
export interface SectionSpec {
  id: string;
  title: string;
  collapsed?: boolean;
  /** "loading" shows the loading line until a patch brings the rows. */
  rows: RowSpec[] | "loading";
}
export interface ListSpec {
  kind: "list";
  id: string;
  title?: string;
  intro?: string[];
  columns?: "auto" | 1 | 2;
  multi?: boolean;
  search?: boolean;
  /** `"close"`: Esc closes the window (a transient picker); the default is q only. */
  esc?: "close";
  /** The row the cursor starts on (its section is opened when it was collapsed). */
  start?: string;
  sections: SectionSpec[];
  keys?: KeySpec[];
  /** A preview pane beside or below the list (see ../preview). */
  preview?: { position?: "right" | "bottom"; has_on_preview?: boolean };
  /** What ⏎ on a row does in the legend (`load`); default `select`. */
  select_desc?: string;
  /** False when Lua has no `on_select`: the legend does not list ⏎ on a row. */
  has_on_select?: boolean;
}

/** Where the cursor can stop: a section header, or one of its rows. */
export interface Stop {
  section: string;
  row?: string;
}

export interface ListState {
  spec: ListSpec;
  collapsed: Record<string, boolean>;
  marked: string[];
  cursor: Stop;
  nav: Nav;
  /** Waiting for the second key of za, zR, zM. */
  z: boolean;
  /** Rows of the viewport: half pages derive from it. */
  page: number;
}

export interface EventOut {
  action: string;
  row?: string;
  section?: string;
  marked: string[];
  query: string;
  /** The tab the event came from, inside a tabs window. */
  tab?: string;
  value?: unknown;
}
export type Effect = { type: "event"; event: EventOut } | { type: "quit" };

export type Action =
  | { type: "key"; key: string }
  | { type: "click"; stop: Stop; select?: boolean }
  | { type: "page"; rows: number }
  | { type: "patch"; ops: { path: string; value: unknown }[] };

export const INTRO_ID = "intro";
export const INTRO_TITLE = "How to read this window";

/** One section as the views see it: the intro is a section whose rows are plain text lines. */
export interface Sect {
  id: string;
  title: string;
  intro: boolean;
  rows: RowSpec[] | "loading";
  lines: string[];
}

export function sectionsOf(spec: ListSpec): Sect[] {
  const out: Sect[] = [];
  if (spec.intro && spec.intro.length > 0) out.push({ id: INTRO_ID, title: INTRO_TITLE, intro: true, rows: [], lines: spec.intro });
  for (const s of spec.sections) out.push({ id: s.id, title: s.title, intro: false, rows: s.rows, lines: [] });
  return out;
}

export const isOpen = (st: ListState, id: string) => st.collapsed[id] !== true;
export const rowsOf = (s: Sect): RowSpec[] => (Array.isArray(s.rows) ? s.rows : []);

/** Every place the cursor can stand; with `all` the rows of folded sections too (search jumps there). */
export function stops(st: ListState, all = false): Stop[] {
  const out: Stop[] = [];
  for (const s of sectionsOf(st.spec)) {
    out.push({ section: s.id });
    if ((all || isOpen(st, s.id)) && !s.intro) for (const r of rowsOf(s)) out.push({ section: s.id, row: r.id });
  }
  return out;
}

const same = (a: Stop, b: Stop) => a.section === b.section && a.row === b.row;
export const stopIndex = (list: Stop[], at: Stop): number =>
  Math.max(
    0,
    list.findIndex((s) => same(s, at)),
  );

export function findRow(spec: ListSpec, stop: Stop): RowSpec | undefined {
  const sec = spec.sections.find((s) => s.id === stop.section);
  return sec && Array.isArray(sec.rows) ? sec.rows.find((r) => r.id === stop.row) : undefined;
}

/** The text a search matches for one stop. */
export function stopText(spec: ListSpec, stop: Stop): string {
  if (!stop.row) return sectionsOf(spec).find((s) => s.id === stop.section)?.title ?? "";
  const r = findRow(spec, stop);
  return r ? [r.mode, r.lhs, r.label, r.hint].filter(Boolean).join(" ") : "";
}

export function matches(st: ListState, query: string, all = false): number[] {
  if (query === "") return [];
  const out: number[] = [];
  stops(st, all).forEach((s, i) => {
    if (score(query, stopText(st.spec, s)) !== null) out.push(i);
  });
  return out;
}

export function initState(spec: ListSpec, page = 20): ListState {
  const collapsed: Record<string, boolean> = {};
  const marked: string[] = [];
  for (const s of spec.sections) {
    if (s.collapsed) collapsed[s.id] = true;
    if (Array.isArray(s.rows)) for (const r of s.rows) if (r.marked && !marked.includes(r.id)) marked.push(r.id);
  }
  // The start row's section must be open for the cursor to stand on it.
  const startSec =
    spec.start === undefined ? undefined : spec.sections.find((s) => Array.isArray(s.rows) && s.rows.some((r) => r.id === spec.start));
  if (startSec) delete collapsed[startSec.id];
  const st: ListState = { spec, collapsed, marked, cursor: { section: "" }, nav: initNav(), z: false, page };
  const first = startSec ? { section: startSec.id, row: spec.start } : stops(st)[0];
  return { ...st, cursor: first ?? { section: "" } };
}

const eventOf = (st: ListState, action: string): EventOut => ({
  action,
  row: st.cursor.row,
  section: st.cursor.section || undefined,
  marked: st.marked,
  query: st.nav.query,
});

function moveTo(st: ListState, index: number): ListState {
  const list = stops(st);
  const at = list[Math.max(0, Math.min(index, list.length - 1))];
  return at ? { ...st, cursor: at } : st;
}

function headerJump(st: ListState, dir: 1 | -1): ListState {
  const list = stops(st);
  const here = stopIndex(list, st.cursor);
  for (let i = here + dir; i >= 0 && i < list.length; i += dir) if (!(list[i] as Stop).row) return moveTo(st, i);
  return st;
}

function setFold(st: ListState, id: string, closed: boolean): ListState {
  if (closed === (st.collapsed[id] === true)) return st;
  const collapsed = { ...st.collapsed };
  if (closed) collapsed[id] = true;
  else delete collapsed[id];
  // Folding from inside a section puts the cursor on its header, so it never points at a hidden row.
  const cursor = closed && st.cursor.section === id ? { section: id } : st.cursor;
  return { ...st, collapsed, cursor };
}

function foldAll(st: ListState, closed: boolean): ListState {
  const collapsed: Record<string, boolean> = {};
  if (closed) for (const s of sectionsOf(st.spec)) collapsed[s.id] = true;
  return { ...st, collapsed, cursor: closed ? { section: st.cursor.section } : st.cursor };
}

function toggleMark(st: ListState): { st: ListState; effects: Effect[] } {
  const id = st.cursor.row;
  if (!id || !st.spec.multi) return { st, effects: [] };
  const row = findRow(st.spec, st.cursor);
  if (row?.disabled) return { st, effects: [] };
  const marked = st.marked.includes(id) ? st.marked.filter((m) => m !== id) : [...st.marked, id];
  const next = { ...st, marked };
  return { st: next, effects: [{ type: "event", event: eventOf(next, "marks") }] };
}

/** ⏎ on the cursor: a header folds, a row is selected. */
function enter(st: ListState): { st: ListState; effects: Effect[] } {
  if (!st.cursor.row) return { st: setFold(st, st.cursor.section, isOpen(st, st.cursor.section)), effects: [] };
  const row = findRow(st.spec, st.cursor);
  if (!row || row.disabled) return { st, effects: [] };
  return { st, effects: [{ type: "event", event: eventOf(st, "select") }] };
}

const NAV_KEYS = new Set(["j", "k", "g", "G", "/", "n", "N", "return", "q"]);

function applyNav(st: ListState, key: string): { st: ListState; effects: Effect[] } {
  // A search jump (⏎ at the prompt, n, N) looks at every row, folded sections included, and opens the
  // section it lands in; every other key moves over what is on screen.
  const jump = st.nav.searching ? key === "return" : (key === "n" || key === "N") && st.nav.pending === "";
  const list = stops(st, jump);
  const ctx = { total: list.length, page: st.page, matches: (q: string) => matches(st, q, jump) };
  const r = navKey({ ...st.nav, cursor: stopIndex(list, st.cursor) }, key, ctx);
  const at = list[r.nav.cursor] ?? st.cursor;
  const moved = jump && r.nav.cursor !== stopIndex(list, st.cursor) && !r.nav.notFound;
  const collapsed = moved && at.row !== undefined && st.collapsed[at.section] ? { ...st.collapsed, [at.section]: false } : st.collapsed;
  if (collapsed !== st.collapsed) delete (collapsed as Record<string, boolean | undefined>)[at.section];
  const next: ListState = { ...st, nav: r.nav, cursor: at, collapsed, z: false };
  if (r.action === "quit") return { st: next, effects: [{ type: "quit" }] };
  if (r.action === "select") return enter(next);
  return { st: next, effects: [] };
}

function key(st: ListState, k: string): { st: ListState; effects: Effect[] } {
  const none = { st, effects: [] as Effect[] };
  // The / prompt owns every key until Enter or Esc.
  if (st.nav.searching) return applyNav(st, k);
  const b = bindings(st.spec, st.nav.query !== "");
  const lookup = (name: string) => b.keys[name];
  if (st.z) {
    const act = lookup(`z${k}`);
    const base = { ...st, z: false };
    return act ? run(base, act, k) : { st: base, effects: [] };
  }
  if (k === "z") return { st: { ...st, z: true, nav: { ...st.nav, count: "", pending: "" } }, effects: [] };
  if (k === "down") return applyNav(st, "j");
  if (k === "up") return applyNav(st, "k");
  if (k === "C-f" || k === "C-b") return none; // nav.ts pages; this window lists no such key
  if ((k === "/" || k === "n" || k === "N") && !st.spec.search) return none;
  if (st.nav.pending === "g" || NAV_KEYS.has(k)) return applyNav(st, k);
  if (/^[0-9]$/.test(k)) return applyNav(st, k);
  const act = lookup(k);
  return act ? run(st, act, k) : none;
}

function run(st: ListState, act: string, _key: string): { st: ListState; effects: Effect[] } {
  const base = { ...st, nav: { ...st.nav, count: "", pending: "" } };
  switch (act) {
    case "header-next":
      return { st: headerJump(base, 1), effects: [] };
    case "header-prev":
      return { st: headerJump(base, -1), effects: [] };
    case "open":
      return { st: setFold(base, base.cursor.section, false), effects: [] };
    case "close":
      return { st: setFold(base, base.cursor.section, true), effects: [] };
    case "fold":
      return { st: setFold(base, base.cursor.section, isOpen(base, base.cursor.section)), effects: [] };
    case "open-all":
      return { st: foldAll(base, false), effects: [] };
    case "close-all":
      return { st: foldAll(base, true), effects: [] };
    case "esc-close":
      return { st: base, effects: [{ type: "quit" }] };
    case "mark":
      return toggleMark(base);
    case "clear":
      return { st: { ...base, nav: { ...base.nav, query: "", notFound: false } }, effects: [] };
    default:
      if (act.startsWith("user:")) return { st: base, effects: [{ type: "event", event: eventOf(base, act.slice(5)) }] };
      return { st: base, effects: [] };
  }
}

/** The row's old position inside its section, clamped; the header when the section has no rows left. */
function nearestInSection(st: ListState, after: Stop[]): Stop | undefined {
  const sec = st.cursor.section;
  if (!st.cursor.row) return undefined;
  const before = stops(st).filter((s) => s.section === sec && s.row);
  const pos = before.findIndex((s) => s.row === st.cursor.row);
  const rows = after.filter((s) => s.section === sec && s.row);
  if (rows.length > 0) return rows[Math.min(Math.max(pos, 0), rows.length - 1)];
  return after.find((s) => s.section === sec && !s.row);
}

function applyOps(st: ListState, ops: { path: string; value: unknown }[]): ListState {
  let spec = st.spec;
  let marked = st.marked;
  let goto: string | undefined;
  for (const op of ops) {
    if (op.path === "title" && typeof op.value === "string") spec = { ...spec, title: op.value };
    else if (op.path === "marks" && Array.isArray(op.value)) marked = op.value.filter((v): v is string => typeof v === "string");
    else if (op.path === "cursor" && typeof op.value === "string") goto = op.value;
    else {
      const m = /^sections\.([^.]+)\.rows$/.exec(op.path);
      if (m && (Array.isArray(op.value) || op.value === "loading")) {
        const id = m[1];
        spec = { ...spec, sections: spec.sections.map((s) => (s.id === id ? { ...s, rows: op.value as RowSpec[] | "loading" } : s)) };
      }
    }
  }
  // The cursor stays on the same id; when that row is gone it takes the nearest stop by index.
  const before = stops(st);
  const idx = stopIndex(before, st.cursor);
  let next: ListState = { ...st, spec };
  // `cursor` (h:select) lands on the row, opening the section that holds it.
  const target = goto === undefined ? undefined : spec.sections.find((s) => Array.isArray(s.rows) && s.rows.some((r) => r.id === goto));
  if (target) {
    const collapsed = { ...st.collapsed };
    delete collapsed[target.id];
    next = { ...next, collapsed, cursor: { section: target.id, row: goto } };
  }
  const after = stops(next);
  const keep = target ? next.cursor : (after.find((s) => same(s, st.cursor)) ?? nearestInSection(st, after));
  const ids = new Set(spec.sections.flatMap((s) => (Array.isArray(s.rows) ? s.rows.map((r) => r.id) : [])));
  const cursor = keep ?? after[Math.min(idx, after.length - 1)] ?? st.cursor;
  return { ...next, marked: marked.filter((id) => ids.has(id)), cursor };
}

export function reduce(st: ListState, action: Action): { state: ListState; effects: Effect[] } {
  switch (action.type) {
    case "key": {
      const r = key(st, action.key);
      return { state: r.st, effects: r.effects };
    }
    case "click": {
      const moved: ListState = { ...st, cursor: action.stop, z: false };
      if (!action.stop.row) return { state: setFold(moved, action.stop.section, isOpen(moved, action.stop.section)), effects: [] };
      if (action.select) {
        const r = enter(moved);
        return { state: r.st, effects: r.effects };
      }
      return { state: moved, effects: [] };
    }
    case "page":
      return { state: { ...st, page: Math.max(1, action.rows) }, effects: [] };
    case "patch":
      return { state: applyOps(st, action.ops), effects: [] };
  }
}
