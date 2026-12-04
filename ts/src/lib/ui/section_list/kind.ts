// SectionList as a Kind, so tabs and the preview pane can wrap it like any other body.

import type { Kind } from "../kind.ts";
import { bindings, legendOf, SEARCH_LEGEND } from "./keytable.ts";
import { findRow, initState, type Action as ListAction, type ListSpec, type ListState, reduce } from "./model.ts";
import { naturalWidth, render } from "./view.ts";

export const listKind: Kind<ListState> = {
  init: (spec: ListSpec, size) => initState(spec, size.h),
  reduce(s, a) {
    if (a.type === "size") return { state: { ...s, page: Math.max(1, (a as { size: { h: number } }).size.h) }, effects: [] };
    if (a.type === "fire") return { state: s, effects: [] };
    const r = reduce(s, a as ListAction);
    return { state: r.state, effects: r.effects };
  },
  render(s, size, theme) {
    const view = render(s, size, theme);
    return {
      rows: view.rows,
      hit(line, x) {
        const pair = view.hits[line];
        const stop = pair && (view.cols === 2 && x >= view.colW + 2 ? pair[1] : pair[0]);
        if (!stop) return null;
        const cur = s.cursor;
        return { type: "click", stop, select: stop.row !== undefined && cur.row === stop.row && cur.section === stop.section };
      },
    };
  },
  legend: (s) => (s.nav.searching ? SEARCH_LEGEND : legendOf(bindings(s.spec, s.nav.query !== ""))),
  capturing: (s) => s.nav.searching,
  row: (s) => s.cursor.row,
  pending: () => undefined,
  label: (s) => (s.cursor.row ? findRow(s.spec, s.cursor)?.label : undefined),
  natural: (s) => naturalWidth(s),
};
