// Tree as an app component: the same window body `ui.tree` opens, for a plugin app that wants a
// tree next to its own panes. Keys, the mouse and the legend work as in the window; the effects
// (a selection, an expand, marks) come back through `onEffect` and the legend through `onLegend`.
import type { ReactNode } from "react";
import type { TreeSpec } from "./ui/tree/model.ts";
import { Widget, type WidgetProps } from "./ui/Widget.tsx";

export interface TreeProps extends Omit<WidgetProps, "spec"> {
  spec: TreeSpec;
}

export function Tree(p: TreeProps): ReactNode {
  return <Widget {...p} />;
}
