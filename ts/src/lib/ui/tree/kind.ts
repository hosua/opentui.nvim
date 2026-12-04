import type { Kind } from "../kind.ts";
import { SEARCH_LEGEND } from "../section_list/keytable.ts";
import { bindings, initState, reduce, stops, type TreeAction, type TreeSpec, type TreeState } from "./model.ts";
import { render } from "./view.ts";

export const treeKind: Kind<TreeState> = {
  init: (spec: TreeSpec, size) => initState(spec, size.h),
  reduce(s, a) {
    if (a.type === "fire") return { state: s, effects: [] };
    return reduce(s, a as TreeAction);
  },
  render(s, size, theme) {
    const view = render(s, size, theme);
    return {
      rows: view.rows,
      hit(line, x) {
        const id = view.ids[line];
        if (id === undefined) return null;
        const v = stops(s).find((n) => n.node.id === id);
        // A press on the chevron folds; a second press on the row selects.
        const chev = 2 + (s.spec.multi ? 2 : 0) + 2 * (v?.depth ?? 0);
        return { type: "click", row: id, select: s.cursor === id, fold: v?.expandable === true && x >= chev && x < chev + 2 };
      },
    };
  },
  legend: (s) =>
    s.nav.searching
      ? SEARCH_LEGEND
      : bindings(s.spec, s.nav.query !== "")
          .binds.filter((b) => !b.hidden)
          .map((b) => ({ key: b.label, desc: b.desc, priority: b.priority })),
  capturing: (s) => s.nav.searching,
  row: (s) => s.cursor,
  pending: () => undefined,
  label: (s) => stops(s).find((n) => n.node.id === s.cursor)?.node.label,
};
