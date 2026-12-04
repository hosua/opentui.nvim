import type { Kind } from "../kind.ts";
import { initState, kindOfTab, legendOf, reduce, type TabsSpec, type TabsState } from "./model.ts";
import { render } from "./view.ts";

const activeKid = (s: TabsState) => {
  const t = s.spec.tabs.find((x) => x.id === s.active);
  return t ? { kind: kindOfTab(t), state: s.kids[t.id] as never } : undefined;
};

export const tabsKind: Kind<TabsState> = {
  init: (spec: TabsSpec, size) => initState(spec, size),
  reduce,
  render,
  legend: legendOf,
  capturing(s) {
    const k = activeKid(s);
    return k ? k.kind.capturing(k.state) : false;
  },
  row(s) {
    const k = activeKid(s);
    return k?.kind.row(k.state);
  },
  pending(s) {
    const k = activeKid(s);
    return k?.kind.pending(k.state);
  },
};
