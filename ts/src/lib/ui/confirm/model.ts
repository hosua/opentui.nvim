// Confirm: a few lines and a few choices; the choice with its key (or the selected one on ⏎)
// answers. Esc and q cancel. State and pure reducer; no React, no I/O.
import { fromNvimKey } from "../../keys.ts";
import type { PriorityItem } from "../../legend.ts";
import type { DialogEffect, PatchOp } from "../common.ts";
import type { DialogKey } from "../useDialog.ts";

export interface ChoiceSpec {
  /** Neovim notation: `y`, `<Space>`. What comes back to Lua. */
  key: string;
  label: string;
  default?: boolean;
  danger?: boolean;
}
export interface ConfirmSpec {
  kind: "confirm";
  id: string;
  title?: string;
  /** Title in the danger colour (drawn by the float); non-default choices are drawn as danger. */
  danger?: boolean;
  /** Colours the title and puts the level's glyph in front; `danger: true` is `"danger"`. */
  level?: "plain" | "info" | "warn" | "danger" | "ok";
  /** A capital answers as its lowercase choice, unless a choice is that capital itself. */
  fold_case?: boolean;
  lines?: string[];
  choices: ChoiceSpec[];
  /** The spec's `keys` table: legend entries and `{ action: "key" }` events (see useDialog). */
  keys?: DialogKey[];
}
export interface ConfirmState {
  spec: ConfirmSpec;
  /** Index of the selected choice. */
  cursor: number;
  /** Rows of the window (the lines share them with the choices); absent: assume it is tall enough. */
  page?: number;
  /** The first line shown when the lines do not fit. */
  scroll: number;
}
export type ConfirmAction =
  | { type: "key"; key: string }
  | { type: "click"; index: number; select?: boolean }
  | { type: "page"; rows: number }
  | { type: "patch"; ops: PatchOp[] };

/** Rows the lines have: the window less one row per choice (at least one). */
export const roomOf = (spec: ConfirmSpec, page: number | undefined): number =>
  page === undefined ? Number.POSITIVE_INFINITY : Math.max(1, page - spec.choices.length);

/** Do the lines not fit? Then `j`/`k` scroll them (the choices keep their own keys) and nothing is cut off. */
export const overflows = (spec: ConfirmSpec, page: number | undefined): boolean => (spec.lines?.length ?? 0) > roomOf(spec, page);

const maxScroll = (spec: ConfirmSpec, page: number | undefined): number =>
  overflows(spec, page) ? (spec.lines?.length ?? 0) - roomOf(spec, page) : 0;

export function initState(spec: ConfirmSpec, page?: number): ConfirmState {
  const d = spec.choices.findIndex((c) => c.default);
  return { spec, cursor: Math.max(d, 0), page, scroll: 0 };
}

/** Whether a choice is drawn in the danger colour. */
export function isDanger(spec: ConfirmSpec, c: ChoiceSpec): boolean {
  if (c.danger !== undefined) return c.danger;
  if (!spec.danger) return false;
  // Nothing says which choice destroys: in a danger dialog it is every one that is not the default.
  return !spec.choices.some((x) => x.danger !== undefined) && !c.default;
}

const keyOf = (c: ChoiceSpec) => fromNvimKey(c.key) ?? c.key;

/** With `fold_case`: the choice a capital letter stands for (`Y` for `y`), when no choice is the capital. */
function foldedChoice(spec: ConfirmSpec, key: string): ChoiceSpec | undefined {
  if (!spec.fold_case || key.length !== 1 || key === key.toLowerCase()) return undefined;
  const lower = key.toLowerCase();
  return spec.choices.find((c) => keyOf(c) === lower);
}

/** Legend text of a choice key: `y`, `space`. */
const labelOf = (c: ChoiceSpec) => {
  const k = keyOf(c);
  return k === "return" ? "enter" : k;
};

/** The legend of the dialog: one entry per choice, then the moves, ⏎ and the cancel key last. */
export function legendOf(spec: ConfirmSpec, page?: number): PriorityItem[] {
  const out: PriorityItem[] = spec.choices.map((c) => ({ key: labelOf(c), desc: c.label, priority: 1 }));
  if (overflows(spec, page)) out.push({ key: "j/k", desc: "scroll", priority: 3 });
  else if (spec.choices.length > 1) out.push({ key: "j/k", desc: "move", priority: 3 });
  out.push({ key: "enter", desc: "select", priority: 2 });
  const qTaken = spec.choices.some((c) => keyOf(c) === "q");
  out.push({ key: qTaken ? "esc" : "esc/q", desc: "cancel", priority: 0 });
  return out;
}

const answer = (c: ChoiceSpec): { effects: DialogEffect[] } => ({
  effects: [{ type: "event", event: { action: "choice", value: c.key } }],
});

export function reduce(st: ConfirmState, a: ConfirmAction): { state: ConfirmState; effects: DialogEffect[] } {
  const n = st.spec.choices.length;
  const move = (d: number) => ({ state: { ...st, cursor: Math.max(0, Math.min(n - 1, st.cursor + d)) }, effects: [] as DialogEffect[] });
  const scrolled = (d: number) => ({
    state: { ...st, scroll: Math.max(0, Math.min(maxScroll(st.spec, st.page), st.scroll + d)) },
    effects: [] as DialogEffect[],
  });
  switch (a.type) {
    case "page":
      return { state: { ...st, page: a.rows, scroll: Math.min(st.scroll, maxScroll(st.spec, a.rows)) }, effects: [] };
    case "patch":
      return { state: st, effects: [] };
    case "click": {
      const state = { ...st, cursor: Math.max(0, Math.min(n - 1, a.index)) };
      const c = st.spec.choices[state.cursor];
      return a.select && c ? { state, ...answer(c) } : { state, effects: [] };
    }
    case "key": {
      // A choice's own key wins over everything below, `q` included.
      const own = st.spec.choices.find((c) => keyOf(c) === a.key) ?? foldedChoice(st.spec, a.key);
      if (own) return { state: st, ...answer(own) };
      switch (a.key) {
        case "return": {
          const c = st.spec.choices[st.cursor];
          return c ? { state: st, ...answer(c) } : { state: st, effects: [] };
        }
        case "escape":
        case "q":
          return { state: st, effects: [{ type: "quit" }] };
        // Only what the legend lists: j/k, with the arrows as their aliases.
        case "j":
        case "down":
          return overflows(st.spec, st.page) ? scrolled(1) : move(1);
        case "k":
        case "up":
          return overflows(st.spec, st.page) ? scrolled(-1) : move(-1);
        default:
          return { state: st, effects: [] };
      }
    }
  }
}
