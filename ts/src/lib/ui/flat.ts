// What table and tree share with each other and with the list: the key table builder (the one
// place that binds keys and the legend), vim navigation over a flat list of row ids, marks, and the
// cursor-keeps-its-id rule after a patch. Pure.

import { score } from "../fuzzy.ts";
import { fromNvimKey, keyLabel } from "../keys.ts";
import { type Nav, type NavAction, navKey } from "../nav.ts";
import { type Bind, type Bindings, freed, type KeySpec, quitBind } from "./section_list/keytable.ts";
import type { Effect, EventOut } from "./section_list/model.ts";

export interface FlatKeys {
  free_keys?: string[];
  multi?: boolean;
  search?: boolean;
  esc?: "close";
  keys?: KeySpec[];
  /** What ⏎ does in the legend; default is `select` (or the kind's own word). */
  select_desc?: string;
  /** False when Lua has no `on_select`: ⏎ does nothing on a row, so the legend does not list it. */
  has_on_select?: boolean;
}

/** Is `k` one of the keys navKey handles for a flat list? (`g` is not, once the spec freed it.) */
export const isNavKey = (spec: FlatKeys, k: string): boolean => NAV_KEYS.has(k) && !(k === "g" && freed(spec, "g"));

/** Keys navKey handles for a flat list. */
export const NAV_KEYS = new Set(["j", "k", "g", "G", "/", "n", "N", "return", "q", "C-d", "C-u"]);

const labelOf = keyLabel;

/**
 * The key table of a flat window: standard navigation, then `middle` (the kind's own keys: sort,
 * expand), then the plugin's keys, then `q close`. It binds the keys and it is the legend.
 */
export function flatBinds(spec: FlatKeys, hasQuery: boolean, middle: Bind[] = [], select = "select"): Bindings {
  const binds: Bind[] = [{ label: "j/k", desc: "move", priority: 2, keys: { j: "nav", k: "nav", down: "nav", up: "nav" } }];
  // A kind whose ⏎ always does something (a tree opens a node) passes its own word and keeps it.
  const enters = spec.has_on_select !== false || spec.select_desc;
  if (enters) binds.push({ label: "enter", desc: spec.select_desc ?? select, priority: 1, keys: { return: "nav" } });
  else binds.push({ label: "", desc: "", priority: 0, keys: { return: "nav" }, hidden: true });
  if (spec.multi) binds.push({ label: "space", desc: "mark", priority: 1, keys: { space: "mark" } });
  if (spec.search) binds.push({ label: "/", desc: "search", priority: 2, keys: { "/": "nav" } });
  if (spec.search && hasQuery) {
    binds.push({ label: "n/N", desc: "next match", priority: 2, keys: { n: "nav", N: "nav" } });
    binds.push({ label: "esc", desc: "clear search", priority: 2, keys: { escape: "clear" } });
  }
  binds.push(...middle);
  binds.push(
    freed(spec, "g")
      ? { label: "G", desc: "last", priority: 5, keys: { G: "nav" } }
      : { label: "gg/G", desc: "ends", priority: 5, keys: { g: "nav", G: "nav" } },
  );
  binds.push({ label: "<C-d>/<C-u>", desc: "half page", priority: 5, keys: { "C-d": "nav", "C-u": "nav" } });
  for (const k of spec.keys ?? []) {
    const name = fromNvimKey(k.key);
    if (name)
      binds.push({
        label: labelOf(k.key),
        desc: k.desc,
        priority: k.priority ?? 1,
        keys: { [name]: `user:${k.action}` },
        danger: k.danger,
      });
  }
  binds.push(quitBind(spec.esc === "close" && !hasQuery));
  const keys: Record<string, string> = {};
  for (const b of binds) Object.assign(keys, b.keys);
  return { binds, keys };
}

export interface FlatNav {
  nav: Nav;
  cursor: string | undefined;
  action: NavAction;
}

/** Vim navigation over `ids` (in display order), the cursor named by id. `text(id)` is what `/` matches. */
export function flatNav(
  nav: Nav,
  page: number,
  ids: readonly string[],
  cursor: string | undefined,
  key: string,
  text: (id: string) => string,
): FlatNav {
  const at = Math.max(0, cursor === undefined ? 0 : ids.indexOf(cursor));
  const ctx = {
    total: ids.length,
    page,
    matches: (q: string) => ids.flatMap((id, i) => (score(q, text(id)) !== null ? [i] : [])),
  };
  const r = navKey({ ...nav, cursor: at }, key, ctx);
  return { nav: r.nav, cursor: ids[r.nav.cursor] ?? cursor, action: r.action };
}

export const eventOf = (action: string, st: { cursor?: string; marked: string[]; nav: Nav }): EventOut => ({
  action,
  row: st.cursor,
  marked: st.marked,
  query: st.nav.query,
});

export const userEvent = (act: string, st: { cursor?: string; marked: string[]; nav: Nav }): Effect[] => [
  { type: "event", event: eventOf(act, st) },
];

/** The id the cursor lands on after the rows changed: the same row, else the same position (clamped). */
export function keepCursor(before: readonly string[], after: readonly string[], cursor: string | undefined): string | undefined {
  if (cursor !== undefined && after.includes(cursor)) return cursor;
  if (after.length === 0) return undefined;
  const pos = cursor === undefined ? 0 : Math.max(0, before.indexOf(cursor));
  return after[Math.min(pos, after.length - 1)];
}

/** Marks that still name a row. */
export const liveMarks = (marked: readonly string[], ids: Iterable<string>): string[] => {
  const set = new Set(ids);
  return marked.filter((m) => set.has(m));
};
