// The busy line: `h:busy(text)` shows a one-line status above the bottom border while a job runs,
// `h:idle()` clears it. It wraps the whole window body, so it works the same for every kind.
import type { Size } from "../layout.ts";
import { clip, fit, type Row } from "../rows.ts";
import type { Action, Kind, KindView, Reduced } from "./kind.ts";

export interface BusyComposite<S> {
  s: S;
  size: Size;
  busy?: string;
}

const room = (c: { size: Size; busy?: string }): Size => (c.busy !== undefined ? { w: c.size.w, h: Math.max(1, c.size.h - 1) } : c.size);

export function withBusy<S>(inner: Kind<S>): Kind<BusyComposite<S>> {
  const resize = (c: BusyComposite<S>): BusyComposite<S> => ({ ...c, s: inner.reduce(c.s, { type: "size", size: room(c) }).state });
  return {
    init(spec, size) {
      return { s: inner.init(spec, size), size };
    },
    reduce(c, a: Action): Reduced<BusyComposite<S>> {
      if (a.type === "size") return { state: resize({ ...c, size: (a as { size: Size }).size }), effects: [] };
      if (a.type === "patch") {
        const ops = (a as { ops: { path: string; value: unknown }[] }).ops;
        let cur = c;
        const rest = [];
        for (const op of ops) {
          if (op.path === "busy") {
            const text = typeof op.value === "string" && op.value !== "" ? op.value : undefined;
            if (text !== cur.busy) cur = resize({ ...cur, busy: text });
          } else rest.push(op);
        }
        if (rest.length === 0) return { state: cur, effects: [] };
        const r = inner.reduce(cur.s, { type: "patch", ops: rest });
        return { state: { ...cur, s: r.state }, effects: r.effects };
      }
      const r = inner.reduce(c.s, a);
      return { state: { ...c, s: r.state }, effects: r.effects };
    },
    render(c, size, theme): KindView {
      if (c.busy === undefined) return inner.render(c.s, size, theme);
      const view = inner.render(c.s, room({ size, busy: c.busy }), theme);
      const bg = theme.transparent ? undefined : theme.tokens.bg;
      const status: Row = fit([{ t: `  ${clip(c.busy, Math.max(1, size.w - 4))}`, fg: theme.tokens.desc }], size.w, bg);
      return { rows: [...view.rows, status], hit: view.hit };
    },
    legend: (c) => inner.legend(c.s),
    capturing: (c) => inner.capturing(c.s),
    row: (c) => inner.row(c.s),
    pending: (c) => inner.pending(c.s),
  };
}
