// The one interface every window body implements (list, table, tree, tabs), so the host draws any
// of them with one component and the composites (a preview pane, a busy line, a tab strip) wrap
// any of them. Pure: a Kind is a reducer plus a view, no React and no I/O. See Widget.tsx for the
// React side and ../../../docs for the three-files rule (model, view, component).

import type { Size } from "../layout.ts";
import type { PriorityItem } from "../legend.ts";
import type { Row } from "../rows.ts";
import type { Theme } from "../theme.ts";
import type { Effect } from "./section_list/model.ts";

export interface PatchOp {
  path: string;
  value: unknown;
}

/** What every body understands. A kind adds its own actions (a click, a sort) under other `type`s. */
export type Action =
  | { type: "key"; key: string }
  | { type: "patch"; ops: PatchOp[] }
  | { type: "size"; size: Size }
  /** The debounce of a preview request ran out: `token` is what `Kind.pending` returned. */
  | { type: "fire"; token: string }
  | { type: string; [k: string]: unknown };

export interface Reduced<S> {
  state: S;
  effects: Effect[];
}

export interface KindView {
  /** Exactly `size.h` rows of exactly `size.w` columns. */
  rows: Row[];
  /** The action a mouse press at (line, x) means, or null. */
  hit(line: number, x: number): Action | null;
}

export interface Kind<S = unknown> {
  init(spec: never, size: Size): S;
  reduce(s: S, a: Action): Reduced<S>;
  render(s: S, size: Size, theme: Theme): KindView;
  /** The legend of the current mode, `q close` last. */
  legend(s: S): PriorityItem[];
  /** True while a text prompt (`/`) owns every key. */
  capturing(s: S): boolean;
  /** The row the cursor is on, for the preview. */
  row(s: S): string | undefined;
  /** A preview request waiting for its debounce (`fire` carries the same token), if any. */
  pending(s: S): string | undefined;
  /** The label of the cursor row, for a preview pane's title. */
  label?(s: S): string | undefined;
  /** The width the body would like (its content), so a preview pane leaves it room. */
  natural?(s: S): number;
}

/** A kind of any state type, for registries. */
// biome-ignore lint/suspicious/noExplicitAny: a registry holds kinds of every state type
export type AnyKind = Kind<any>;

export const noEffects: Effect[] = [];

/** `q close` stays last; entries are inserted before it. */
export function beforeQuit(legend: PriorityItem[], ...items: PriorityItem[]): PriorityItem[] {
  const last = legend[legend.length - 1];
  if (last && (last.key === "q" || last.key === "q/Esc")) return [...legend.slice(0, -1), ...items, last];
  return [...legend, ...items];
}
