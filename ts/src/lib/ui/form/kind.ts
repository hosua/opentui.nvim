// Form as a Kind, so it can be the body of a tab (a Settings tab next to the lists). The reducer
// and the rows are the dialog's; this adapts the effects to the window's (an event carries `marked`
// and `query`, which a form has none of) and the legend's last entry to `q close`.
import type { PriorityItem } from "../../legend.ts";
import type { Kind } from "../kind.ts";
import type { Effect } from "../section_list/model.ts";
import { type FormAction, type FormSpec, type FormState, initState, legendOf, reduce } from "./model.ts";
import { render } from "./view.ts";

const effectOf = (e: ReturnType<typeof reduce>["effects"][number]): Effect =>
  e.type === "event"
    ? { type: "event", event: { action: e.event.action, row: e.event.row, value: e.event.value, marked: [], query: "" } }
    : e;

export const formKind: Kind<FormState> = {
  init: (spec: FormSpec) => initState(spec),
  reduce(s, a) {
    if (a.type === "size" || a.type === "fire") return { state: s, effects: [] };
    const r = reduce(s, a as FormAction);
    return { state: r.state, effects: r.effects.map(effectOf) };
  },
  render(s, size, theme) {
    const view = render(s, size, theme);
    return {
      rows: view.rows,
      hit(line) {
        const index = view.hits[line] ?? -1;
        return index >= 0 ? { type: "click", index, select: s.cursor === index } : null;
      },
    };
  },
  legend(s): PriorityItem[] {
    // Esc closes the window from a tab as `q` does elsewhere; typing keeps its own legend
    return legendOf(s).map((i) => (i.key === "esc/q" ? { key: "q/Esc", desc: "close", priority: 0 } : i));
  },
  capturing: (s) => s.edit !== null,
  row: () => undefined,
  pending: () => undefined,
};
