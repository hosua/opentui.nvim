import type { Kind } from "../kind.ts";
import { FILTER_LEGEND, SEARCH_LEGEND as SEARCH } from "../section_list/keytable.ts";
import {
  initState,
  isFilter,
  legendBindings,
  reduce,
  rowList,
  type TableAction,
  type TableSpec,
  type TableState,
  visible,
} from "./model.ts";
import { naturalWidth, render } from "./view.ts";

export const tableKind: Kind<TableState> = {
  init: (spec: TableSpec, size) => initState(spec, Math.max(1, size.h - 1)),
  reduce(s, a) {
    if (a.type === "fire") return { state: s, effects: [] };
    return reduce(s, a as TableAction);
  },
  render(s, size, theme) {
    const view = render(s, size, theme);
    return {
      rows: view.rows,
      hit(line, x) {
        const id = view.ids[line];
        if (id === undefined) return null;
        // a press on the chevron of a row that folds folds it; a second press on the row selects
        const v = visible(s).find((n) => n.row.id === id);
        const chev = 2 + (s.spec.multi ? 2 : 0) + 2 * (v?.depth ?? 0);
        return { type: "click", row: id, select: s.cursor === id, fold: v?.kids === true && x >= chev && x < chev + 2 };
      },
    };
  },
  legend: (s) =>
    s.nav.searching
      ? isFilter(s.spec)
        ? FILTER_LEGEND
        : SEARCH
      : legendBindings(s)
          .binds.filter((b) => !b.hidden)
          .map((b) => ({ key: b.label, desc: b.desc, priority: b.priority })),
  capturing: (s) => s.nav.searching,
  row: (s) => s.cursor,
  pending: () => undefined,
  // a row's name is its first column
  label: (s) => {
    const first = s.spec.columns[0];
    const r = rowList(s.spec).find((x) => x.id === s.cursor);
    return first && r ? r.cells[first.id] || undefined : undefined;
  },
  natural: (s) => naturalWidth(s),
};
