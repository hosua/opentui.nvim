// Tabs state and its pure reducer: a strip of tabs over any bodies (list, table, tree). Every tab
// keeps its own state (cursor, folds, marks, sort), so switching back finds things as they were.
// `1`-`9`, `[` and `]` switch, unless the tab is reading a `/` query. The legend is the active tab's.
import type { Size } from "../../layout.ts";
import type { PriorityItem } from "../../legend.ts";
import type { Action, AnyKind, PatchOp } from "../kind.ts";
import { beforeQuit } from "../kind.ts";
import { kindFor } from "../kinds.ts";
import type { Effect } from "../section_list/model.ts";

export interface TabSpec {
  id: string;
  title: string;
  spec: { kind: "list" | "table" | "tree" | "form"; preview?: unknown };
}
export interface TabsSpec {
  kind: "tabs";
  id: string;
  title?: string;
  tabs: TabSpec[];
  active?: string;
  has_on_tab?: boolean;
}

export interface TabsState {
  spec: TabsSpec;
  active: string;
  kids: Record<string, unknown>;
  size: Size;
}

/** The body size under the strip (one row of tabs, one of rule). */
export const bodySize = (size: Size): Size => ({ w: size.w, h: Math.max(1, size.h - 2) });

export const kindOfTab = (t: TabSpec): AnyKind => kindFor(t.spec);

export function initState(spec: TabsSpec, size: Size): TabsState {
  const kids: Record<string, unknown> = {};
  for (const t of spec.tabs) kids[t.id] = kindOfTab(t).init(t.spec as never, bodySize(size));
  const active = spec.active && spec.tabs.some((t) => t.id === spec.active) ? spec.active : (spec.tabs[0]?.id ?? "");
  return { spec, active, kids, size };
}

const tabOf = (st: TabsState, id: string) => st.spec.tabs.find((t) => t.id === id);
const indexOf = (st: TabsState, id: string) => st.spec.tabs.findIndex((t) => t.id === id);

export const TAB_LEGEND = (n: number): PriorityItem[] => [
  { key: `1-${Math.min(n, 9)}`, desc: "tab", priority: 2 },
  { key: "[/]", desc: "prev/next tab", priority: 4 },
];

export function legendOf(st: TabsState): PriorityItem[] {
  const t = tabOf(st, st.active);
  if (!t) return [{ key: "q", desc: "close", priority: 0 }];
  const kind = kindOfTab(t);
  const kid = kind.legend(st.kids[t.id] as never);
  if (kind.capturing(st.kids[t.id] as never)) return kid;
  return beforeQuit(kid, ...(st.spec.tabs.length > 1 ? TAB_LEGEND(st.spec.tabs.length) : []));
}

type R = { state: TabsState; effects: Effect[] };

function select(st: TabsState, id: string): R {
  if (id === st.active || !tabOf(st, id)) return { state: st, effects: [] };
  const next = { ...st, active: id };
  const fx: Effect[] = st.spec.has_on_tab ? [{ type: "event", event: { action: "tab", tab: id, marked: [], query: "" } }] : [];
  return { state: next, effects: fx };
}

function forward(st: TabsState, id: string, a: Action): R {
  const t = tabOf(st, id);
  if (!t) return { state: st, effects: [] };
  const r = kindOfTab(t).reduce(st.kids[id] as never, a);
  const effects = r.effects.map((e): Effect => (e.type === "event" ? { type: "event", event: { ...e.event, tab: id } } : e));
  return { state: { ...st, kids: { ...st.kids, [id]: r.state } }, effects };
}

export function reduce(st: TabsState, a: Action): R {
  if (a.type === "size") {
    const size = (a as { size: Size }).size;
    let cur: TabsState = { ...st, size };
    for (const t of st.spec.tabs) cur = forward(cur, t.id, { type: "size", size: bodySize(size) }).state;
    return { state: cur, effects: [] };
  }
  if (a.type === "tab") return select(st, (a as unknown as { id: string }).id);
  if (a.type === "patch") {
    let cur = st;
    const byTab = new Map<string, PatchOp[]>();
    for (const op of (a as { ops: PatchOp[] }).ops) {
      const m = /^tabs\.([^.]+)\.(.+)$/.exec(op.path);
      if (m) byTab.set(m[1] as string, [...(byTab.get(m[1] as string) ?? []), { path: m[2] as string, value: op.value }]);
      else if (op.path === "title" && typeof op.value === "string") cur = { ...cur, spec: { ...cur.spec, title: op.value } };
      else if (op.path === "active" && typeof op.value === "string") cur = select(cur, op.value).state;
    }
    const effects: Effect[] = [];
    for (const [id, ops] of byTab) {
      const r = forward(cur, id, { type: "patch", ops });
      cur = r.state;
      effects.push(...r.effects);
    }
    return { state: cur, effects };
  }
  if (a.type === "fire") return forward(st, st.active, a);
  const t = tabOf(st, st.active);
  if (!t) return { state: st, effects: [] };
  if (a.type === "key") {
    const key = (a as { key: string }).key;
    const kind = kindOfTab(t);
    if (!kind.capturing(st.kids[t.id] as never)) {
      const n = st.spec.tabs.length;
      if (/^[1-9]$/.test(key)) {
        const to = st.spec.tabs[Number(key) - 1];
        return to ? select(st, to.id) : { state: st, effects: [] };
      }
      if (key === "[" || key === "]") {
        const at = indexOf(st, st.active);
        const to = st.spec.tabs[(at + (key === "]" ? 1 : n - 1)) % n];
        return to ? select(st, to.id) : { state: st, effects: [] };
      }
    }
  }
  return forward(st, st.active, a);
}
