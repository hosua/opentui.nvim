// A preview pane for any body: wraps a Kind (list, table, tree) so its cursor row drives a pane
// beside or below it. Keys: `p` shows or hides the pane, `<C-f>`/`<C-b>` scroll it. The pane is
// asked for the row after a debounce (the component fires `fire` with the token `pending`
// returned); Lua answers with a `preview` patch, and an answer for a row the cursor already left
// is dropped. A window too small for the pane draws the body alone and drops `p` from the legend.
import type { Size } from "../../layout.ts";
import type { PriorityItem } from "../../legend.ts";
import { fit, type Row } from "../../rows.ts";
import { type Action, type AnyKind, beforeQuit, type Kind, type KindView, type Reduced } from "../kind.ts";
import type { Effect } from "../section_list/model.ts";
import { fits, initPv, layout, maxScroll, type PreviewContent, type PreviewSpec, type PvState } from "./model.ts";
import { dividerRow, paneRows } from "./view.ts";

export interface PvComposite<S> {
  s: S;
  size: Size;
  pv: PvState;
}

const PREVIEW_LEGEND: PriorityItem = { key: "p", desc: "preview", priority: 3 };
const SCROLL_LEGEND: PriorityItem = { key: "<C-f>/<C-b>", desc: "scroll preview", priority: 5 };

export const shown = (pv: PvState, size: Size): boolean => pv.visible && fits(pv.spec, size, pv.want);

export function withPreview<S>(inner: Kind<S>): Kind<PvComposite<S>> {
  /** Tell the body how much room it has now (the pane may have appeared or gone). */
  const resize = (c: PvComposite<S>): PvComposite<S> => ({
    ...c,
    s: inner.reduce(c.s, { type: "size", size: layout(c.pv, c.size).inner }).state,
  });

  /** The row under the cursor changed? Then the pane wants a new preview. */
  const settle = (c: PvComposite<S>): PvComposite<S> => {
    const row = inner.row(c.s);
    const label = inner.label?.(c.s);
    const want = inner.natural?.(c.s);
    if (label !== c.pv.label || want !== c.pv.want) c = { ...c, pv: { ...c.pv, label, want } };
    if (row === c.pv.row) return c;
    const pending = row !== undefined && shown(c.pv, c.size) ? row : undefined;
    return { ...c, pv: { ...c.pv, row, scroll: 0, pending } };
  };

  const toggle = (c: PvComposite<S>): PvComposite<S> => {
    const visible = !c.pv.visible;
    const row = c.pv.row;
    const want = visible && fits(c.pv.spec, c.size, c.pv.want) && row !== undefined && c.pv.content?.row !== row;
    return resize({ ...c, pv: { ...c.pv, visible, pending: want ? row : undefined } });
  };

  const scrolled = (c: PvComposite<S>, dir: 1 | -1): PvComposite<S> => {
    const lay = layout(c.pv, c.size);
    if (!lay.pane) return c;
    const page = Math.max(1, lay.pane.size.h - 3);
    const scroll = Math.max(0, Math.min(maxScroll(c.pv, lay.pane), c.pv.scroll + dir * page));
    return { ...c, pv: { ...c.pv, scroll } };
  };

  const patched = (c: PvComposite<S>, ops: { path: string; value: unknown }[]): Reduced<PvComposite<S>> => {
    let cur = c;
    const rest = [];
    for (const op of ops) {
      if (op.path !== "preview") {
        rest.push(op);
        continue;
      }
      const v = op.value as PreviewContent | null;
      // An answer for a row the cursor already left is dropped.
      if (v && v.row === cur.pv.row) cur = { ...cur, pv: { ...cur.pv, content: v, scroll: 0 } };
      else if (v === null) cur = { ...cur, pv: { ...cur.pv, content: undefined } };
    }
    if (rest.length === 0) return { state: cur, effects: [] };
    const r = inner.reduce(cur.s, { type: "patch", ops: rest });
    return { state: settle({ ...cur, s: r.state }), effects: r.effects };
  };

  return {
    init(spec: { preview?: PreviewSpec }, size) {
      const pv = initPv(spec.preview ?? {}, (spec as { free_keys?: string[] }).free_keys);
      // the body's natural width is known before its size: ask a body of the full width first
      const first = inner.init(spec as never, size);
      const pv0 = { ...pv, label: inner.label?.(first), want: inner.natural?.(first) };
      const s = inner.init(spec as never, layout(pv0, size).inner);
      const row = inner.row(s);
      const c: PvComposite<S> = { s, size, pv: { ...pv0, row } };
      return shown(c.pv, size) && row !== undefined ? { ...c, pv: { ...c.pv, pending: row } } : c;
    },
    reduce(c, a: Action): Reduced<PvComposite<S>> {
      if (a.type === "size") {
        const size = (a as { size: Size }).size;
        return { state: resize({ ...c, size }), effects: [] };
      }
      if (a.type === "patch") return patched(c, (a as { ops: { path: string; value: unknown }[] }).ops);
      if (a.type === "fire") {
        const row = c.pv.pending;
        if (row === undefined || (a as { token: string }).token !== row) return { state: c, effects: [] };
        const fx: Effect = { type: "event", event: { action: "preview", row, marked: [], query: "" } };
        return { state: { ...c, pv: { ...c.pv, pending: undefined, content: { row, kind: "loading" } } }, effects: [fx] };
      }
      if (a.type === "key" && !inner.capturing(c.s)) {
        const key = (a as { key: string }).key;
        // `p` is in the legend only where the pane fits, so it does nothing where it does not.
        if (key === "p" && !c.pv.freeP && fits(c.pv.spec, c.size, c.pv.want)) return { state: toggle(c), effects: [] };
        if (key === "C-f" || key === "C-b") return { state: scrolled(c, key === "C-f" ? 1 : -1), effects: [] };
      }
      const r = inner.reduce(c.s, a);
      return { state: settle({ ...c, s: r.state }), effects: r.effects };
    },
    render(c, size, theme): KindView {
      const lay = layout(c.pv, size);
      const view = inner.render(c.s, lay.inner, theme);
      if (!lay.pane) return view;
      const pane = paneRows(c.pv, lay.pane, theme);
      const border = theme.tokens.border;
      const bg = theme.transparent ? undefined : theme.tokens.bg;
      if (lay.pane.position === "right") {
        const rows: Row[] = view.rows.map((r, i) => [...r, { t: "│", fg: border, bg }, ...(pane[i] ?? fit([], lay.pane?.size.w ?? 0, bg))]);
        return { rows, hit: (line, x) => (x < lay.inner.w ? view.hit(line, x) : null) };
      }
      const rows: Row[] = [...view.rows, dividerRow(c.pv, size.w, theme), ...pane];
      return { rows, hit: (line, x) => (line < lay.inner.h ? view.hit(line, x) : null) };
    },
    legend(c) {
      const base = inner.legend(c.s);
      if (inner.capturing(c.s) || !fits(c.pv.spec, c.size, c.pv.want)) return base;
      return beforeQuit(base, ...(c.pv.freeP ? [] : [PREVIEW_LEGEND]), ...(c.pv.visible ? [SCROLL_LEGEND] : []));
    },
    capturing: (c) => inner.capturing(c.s),
    row: (c) => inner.row(c.s),
    pending: (c) => c.pv.pending,
  };
}

export type { AnyKind };
