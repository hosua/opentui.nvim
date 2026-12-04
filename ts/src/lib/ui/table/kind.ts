import type { Kind } from "../kind.ts";
import { SEARCH_LEGEND as SEARCH } from "../section_list/keytable.ts";
import { bindings, initState, reduce, rowList, type TableAction, type TableSpec, type TableState } from "./model.ts";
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
      hit(line) {
        const id = view.ids[line];
        return id === undefined ? null : { type: "click", row: id, select: s.cursor === id };
      },
    };
  },
  legend: (s) =>
    s.nav.searching
      ? SEARCH
      : bindings(s.spec, s.nav.query !== "")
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
