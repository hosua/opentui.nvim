import type { Kind } from "../kind.ts";
import { SEARCH_LEGEND as SEARCH } from "../section_list/keytable.ts";
import { bindings, initState, reduce, type TableAction, type TableSpec, type TableState } from "./model.ts";
import { render } from "./view.ts";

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
};
