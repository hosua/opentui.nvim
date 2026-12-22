// SectionList state and its pure reducer: cursor, folds, marks, search. No React, no I/O.
// The key table (keytable.ts) says which key does what; this file does it. Navigation is
// nav.ts for what vim users expect (counts, j k gg G, the / prompt, n N) plus the section keys.
import { score } from "../../fuzzy.ts";
import { initNav, type Nav, navKey } from "../../nav.ts";
import { markRange, rangeBetween } from "../flat.ts";
import { bindings, freed, type KeySpec } from "./keytable.ts";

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
/** A titled run of a section's rows: `rows` is flat, the groups say how many rows each takes, in order. */
export interface GroupSpec {
  id: string;
  title?: string;
  count: number;
}
export interface SectionSpec {
  id: string;
  title: string;
  /** Shown after the count: `▾ Title (N)  ·  subtitle`. */
  subtitle?: string;
  collapsed?: boolean;
  /** The header has no `(N)`: the count of rows says nothing here (a section of one thing). */
  hide_count?: boolean;
  /** "loading" shows the loading line until a patch brings the rows. */
  rows: RowSpec[] | "loading";
  /** Titled runs of `rows`. Each title is a cursor stop (⏎ folds the section) and a J/K stop. */
  groups?: GroupSpec[];
}
/** A styled piece of an intro line: `hl` is a theme token (key, mode, desc, section, …). */
export interface IntroSeg {
  t: string;
  hl?: string;
  /** A break point: the text between two separators is never split, and a wrapped line drops the separator. */
  sep?: boolean;
}
/** An intro line: plain text, or styled segments that wrap at the separators with a hanging indent. */
export type IntroLine = string | { segs: IntroSeg[]; hang?: number };
export interface ListSpec {
  kind: "list";
  id: string;
  title?: string;
  intro?: IntroLine[];
  /** The intro's header (default "How to read this window"). */
  intro_title?: string;
  /** The intro starts folded. */
  intro_collapsed?: boolean;
  /** `inline`: headers read `▾ Title (N)  ·  subtitle`, indented 2, with blank lines between blocks. */
  section_style?: "block" | "inline";
  /** Row columns shared by every open section: the mode letters padded to `mode`, the key column capped at `lhs_max`. */
  row_columns?: { mode?: number; lhs_max?: number };
  /** The least a label keeps (cells) before two columns fall back to one. */
  label_min?: number;
  /** The widest one column grows when the window is sized to its content (cells). */
  max_width?: number;
  columns?: "auto" | 1 | 2;
  multi?: boolean;
  search?: boolean;
  /** `filter`: `/` narrows the list as you type (query line, match count); absent: `/` jumps to matches. */
  search_mode?: "filter";
  /** The core's own keys handed to the plugin: `p` (preview toggle), `g` (the `gg` prefix). */
  free_keys?: string[];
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

/** Where the cursor can stop: a section header, a group title inside it, or one of its rows. */
export interface Stop {
  section: string;
  row?: string;
  group?: string;
}

export interface ListState {
  spec: ListSpec;
  collapsed: Record<string, boolean>;
  marked: string[];
  /** The row a visual range (`V`) started on; the range runs from it to the cursor. */
  range?: string;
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

/** A group as the views see it: its rows in hand. */
export interface Grp {
  id: string;
  title?: string;
  rows: RowSpec[];
}

/** One section as the views see it: the intro is a section whose rows are text lines. */
export interface Sect {
  id: string;
  title: string;
  subtitle?: string;
  hideCount?: boolean;
  intro: boolean;
  rows: RowSpec[] | "loading";
  /** The intro's lines as written (plain or styled). */
  lines: IntroLine[];
  /** The rows cut into groups; absent when the section has none. */
  groups?: Grp[];
}

export const plainOf = (l: IntroLine): string => (typeof l === "string" ? l : l.segs.map((x) => x.t).join(""));

/** The groups of a section with their rows (a group takes `count` rows in order; leftover rows follow untitled). */
export function groupsOf(s: SectionSpec): Grp[] | undefined {
  if (!s.groups || s.groups.length === 0 || !Array.isArray(s.rows)) return undefined;
  const out: Grp[] = [];
  let at = 0;
  for (const g of s.groups) {
    // a group with no rows leaves no title behind (as keymap-helper's own renderer)
    if (g.count > 0) out.push({ id: g.id, title: g.title, rows: s.rows.slice(at, at + g.count) });
    at += g.count;
  }
  if (at < s.rows.length) out.push({ id: "", rows: s.rows.slice(at) });
  return out;
}

export function sectionsOf(spec: ListSpec): Sect[] {
  const out: Sect[] = [];
  if (spec.intro && spec.intro.length > 0)
    out.push({ id: INTRO_ID, title: spec.intro_title ?? INTRO_TITLE, intro: true, rows: [], lines: spec.intro });
  for (const s of spec.sections)
    out.push({
      id: s.id,
      title: s.title,
      subtitle: s.subtitle,
      hideCount: s.hide_count,
      intro: false,
      rows: s.rows,
      lines: [],
      groups: groupsOf(s),
    });
  return out;
}

export const isOpen = (st: ListState, id: string) => st.collapsed[id] !== true;
export const rowsOf = (s: Sect): RowSpec[] => (Array.isArray(s.rows) ? s.rows : []);

/** The text a search or a filter matches for one row. */
export const rowText = (r: RowSpec): string => [r.mode, r.lhs, r.label, r.hint].filter(Boolean).join(" ");

export const isFilter = (spec: { search?: boolean; search_mode?: string }): boolean =>
  spec.search === true && spec.search_mode === "filter";

/** What the list is narrowed to right now: the query being typed, else the one that was kept. "" when none (or not a filter list). */
export const filterText = (st: ListState): string => (isFilter(st.spec) ? (st.nav.searching ? st.nav.input : st.nav.query) : "");

/**
 * The list as it looks under its filter: only the rows that match, only the sections and groups that
 * still have rows, every section open, no intro. Without a filter it is `st` itself. Row ids are
 * unchanged, so the cursor, the marks and every lookup by id work on either.
 */
export function shown(st: ListState): ListState {
  const q = filterText(st);
  if (q === "") return st;
  const sections: SectionSpec[] = [];
  for (const sec of st.spec.sections) {
    if (!Array.isArray(sec.rows)) {
      sections.push(sec);
      continue;
    }
    const keep = (r: RowSpec) => score(q, rowText(r)) !== null;
    const rows = sec.rows.filter(keep);
    if (rows.length === 0) continue;
    const grps = groupsOf(sec);
    const groups = grps
      ?.filter((g) => g.id !== "")
      .map((g) => ({ id: g.id, title: g.title, count: g.rows.filter(keep).length }))
      .filter((g) => g.count > 0);
    sections.push({ ...sec, rows, groups: groups && groups.length > 0 ? groups : undefined });
  }
  return { ...st, spec: { ...st.spec, intro: undefined, sections }, collapsed: {} };
}

/** Rows that match the filter and rows there are, for the status line ("3 of 12"). */
export function filterCounts(st: ListState): { shown: number; total: number } {
  const count = (s: ListState) => s.spec.sections.reduce((n, sec) => n + (Array.isArray(sec.rows) ? sec.rows.length : 0), 0);
  return { shown: count(shown(st)), total: count(st) };
}

/** Every place the cursor can stand; with `all` the rows of folded sections too (search jumps there). */
export function stops(state: ListState, all = false): Stop[] {
  const st = shown(state);
  const out: Stop[] = [];
  for (const s of sectionsOf(st.spec)) {
    out.push({ section: s.id });
    if (!(all || isOpen(st, s.id)) || s.intro) continue;
    if (s.groups) {
      for (const g of s.groups) {
        if (g.title !== undefined) out.push({ section: s.id, group: g.id });
        for (const r of g.rows) out.push({ section: s.id, row: r.id });
      }
    } else for (const r of rowsOf(s)) out.push({ section: s.id, row: r.id });
  }
  return out;
}

const same = (a: Stop, b: Stop) => a.section === b.section && a.row === b.row && a.group === b.group;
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
  if (stop.group !== undefined) {
    const sec = spec.sections.find((s) => s.id === stop.section);
    return (sec && groupsOf(sec)?.find((g) => g.id === stop.group)?.title) ?? "";
  }
  if (!stop.row) return sectionsOf(spec).find((s) => s.id === stop.section)?.title ?? "";
  const r = findRow(spec, stop);
  return r ? rowText(r) : "";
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
  if (spec.intro_collapsed && spec.intro && spec.intro.length > 0) collapsed[INTRO_ID] = true;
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

/** The rows on screen in order, headers left out. */
const rowIds = (st: ListState): string[] => stops(st).flatMap((s) => (s.row === undefined ? [] : [s.row]));

/** The rows a range covers right now (none when no range is open). */
export const rangeRows = (st: ListState): string[] => rangeBetween(rowIds(st), st.range, st.cursor.row);

/** `V` starts a range at the cursor row; `V` or space again marks every row from there to the cursor. */
function markRows(st: ListState): { st: ListState; effects: Effect[] } {
  if (st.range === undefined) return toggleMark(st);
  const rows = rangeRows(st).filter(
    (id) => !st.spec.sections.some((s) => Array.isArray(s.rows) && s.rows.some((r) => r.id === id && r.disabled)),
  );
  const next = { ...st, marked: markRange(st.marked, rows), range: undefined };
  return { st: next, effects: [{ type: "event", event: eventOf(next, "marks") }] };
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
  if (st.cursor.section === "") return { st, effects: [] };
  if (!st.cursor.row) return { st: setFold(st, st.cursor.section, isOpen(st, st.cursor.section)), effects: [] };
  const row = findRow(st.spec, st.cursor);
  if (!row || row.disabled) return { st, effects: [] };
  return { st, effects: [{ type: "event", event: eventOf(st, "select") }] };
}

const NAV_KEYS = new Set(["j", "k", "g", "G", "home", "end", "/", "n", "N", "return", "q"]);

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

/** After the filter changed: the cursor stays where it is when that stop is still listed, else goes to the first row. */
function settle(st: ListState, top = false): ListState {
  const list = stops(st);
  if (!top && list.some((s) => same(s, st.cursor))) return st;
  const first = list.find((s) => s.row !== undefined) ?? list[0];
  return { ...st, cursor: first ?? { section: "" } };
}

/** Keys at the `/` prompt of a filter list: text edits the query, the list follows it at once. */
function filterKey(st: ListState, k: string): { st: ListState; effects: Effect[] } {
  const none = { st, effects: [] as Effect[] };
  const nav = st.nav;
  const edit = (input: string): { st: ListState; effects: Effect[] } => ({
    st: settle({ ...st, nav: { ...nav, input, notFound: false } }, input !== ""),
    effects: [],
  });
  switch (k) {
    case "escape":
      // abandon what was typed; the filter that was kept before `/` comes back
      return { st: settle({ ...st, nav: { ...nav, searching: false, input: "" } }), effects: [] };
    case "return":
      return { st: settle({ ...st, nav: { ...nav, searching: false, input: "", query: nav.input } }), effects: [] };
    case "backspace":
      return edit([...nav.input].slice(0, -1).join(""));
    case "space":
      return edit(`${nav.input} `);
    case "down":
    case "C-n":
    case "up":
    case "C-p": {
      const list = stops(st);
      const at = stopIndex(list, st.cursor);
      const next = list[Math.max(0, Math.min(list.length - 1, at + (k === "down" || k === "C-n" ? 1 : -1)))];
      return next ? { st: { ...st, cursor: next }, effects: [] } : none;
    }
    default:
      return [...k].length === 1 ? edit(nav.input + k) : none;
  }
}

function key(st: ListState, k: string): { st: ListState; effects: Effect[] } {
  const none = { st, effects: [] as Effect[] };
  // The / prompt owns every key until Enter or Esc.
  if (st.nav.searching) return isFilter(st.spec) ? filterKey(st, k) : applyNav(st, k);
  if (isFilter(st.spec)) {
    // `/` starts from the kept filter, and there is no n/N: the list itself is the match list
    if (k === "/")
      return {
        st: { ...st, nav: { ...st.nav, count: "", pending: "", searching: true, input: st.nav.query, notFound: false } },
        effects: [],
      };
    if (k === "n" || k === "N") return none;
  }
  const b = bindings(st.spec, st.nav.query !== "", st.range !== undefined);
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
  if (st.nav.pending === "g" || (NAV_KEYS.has(k) && !(k === "g" && freed(st.spec, "g")))) return applyNav(st, k);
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
      return markRows(base);
    case "range":
      if (!base.spec.multi || !base.cursor.row) return { st: base, effects: [] };
      return base.range === undefined ? { st: { ...base, range: base.cursor.row }, effects: [] } : markRows(base);
    case "range-cancel":
      return { st: { ...base, range: undefined }, effects: [] };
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
        // plain rows for a grouped section drop its groups: the counts no longer describe them
        spec = {
          ...spec,
          sections: spec.sections.map((s) => (s.id === id ? { ...s, rows: op.value as RowSpec[] | "loading", groups: undefined } : s)),
        };
      }
      const g = /^sections\.([^.]+)\.groups$/.exec(op.path);
      const gv = op.value as { rows?: RowSpec[]; groups?: GroupSpec[] } | null;
      if (g && gv && Array.isArray(gv.rows) && Array.isArray(gv.groups)) {
        const id = g[1];
        const next = { rows: gv.rows, groups: gv.groups };
        spec = { ...spec, sections: spec.sections.map((s) => (s.id === id ? { ...s, ...next } : s)) };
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
  return {
    ...next,
    marked: marked.filter((id) => ids.has(id)),
    range: st.range !== undefined && ids.has(st.range) ? st.range : undefined,
    cursor,
  };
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
