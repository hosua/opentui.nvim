// Confirm: a few lines and a few choices; the choice with its key (or the selected one on ⏎)
// answers. Esc and q cancel. State and pure reducer; no React, no I/O.
import { fromNvimKey } from "../../keys.ts";
import type { PriorityItem } from "../../legend.ts";
import type { DialogEffect, PatchOp } from "../common.ts";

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
  lines?: string[];
  choices: ChoiceSpec[];
}
export interface ConfirmState {
  spec: ConfirmSpec;
  /** Index of the selected choice. */
  cursor: number;
}
export type ConfirmAction =
  | { type: "key"; key: string }
  | { type: "click"; index: number; select?: boolean }
  | { type: "page"; rows: number }
  | { type: "patch"; ops: PatchOp[] };

export function initState(spec: ConfirmSpec): ConfirmState {
  const d = spec.choices.findIndex((c) => c.default);
  return { spec, cursor: Math.max(d, 0) };
}

/** Whether a choice is drawn in the danger colour. */
export function isDanger(spec: ConfirmSpec, c: ChoiceSpec): boolean {
  if (c.danger !== undefined) return c.danger;
  if (!spec.danger) return false;
  // Nothing says which choice destroys: in a danger dialog it is every one that is not the default.
  return !spec.choices.some((x) => x.danger !== undefined) && !c.default;
}

const keyOf = (c: ChoiceSpec) => fromNvimKey(c.key) ?? c.key;

/** Legend text of a choice key: `y`, `space`. */
const labelOf = (c: ChoiceSpec) => {
  const k = keyOf(c);
  return k === "return" ? "enter" : k;
};

/** The legend of the dialog: one entry per choice, then the moves, ⏎ and the cancel key last. */
export function legendOf(spec: ConfirmSpec): PriorityItem[] {
  const out: PriorityItem[] = spec.choices.map((c) => ({ key: labelOf(c), desc: c.label, priority: 1 }));
  if (spec.choices.length > 1) out.push({ key: "j/k", desc: "move", priority: 3 });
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
  switch (a.type) {
    case "page":
    case "patch":
      return { state: st, effects: [] };
    case "click": {
      const state = { ...st, cursor: Math.max(0, Math.min(n - 1, a.index)) };
      const c = st.spec.choices[state.cursor];
      return a.select && c ? { state, ...answer(c) } : { state, effects: [] };
    }
    case "key": {
      // A choice's own key wins over everything below, `q` included.
      const own = st.spec.choices.find((c) => keyOf(c) === a.key);
      if (own) return { state: st, ...answer(own) };
      switch (a.key) {
        case "return": {
          const c = st.spec.choices[st.cursor];
          return c ? { state: st, ...answer(c) } : { state: st, effects: [] };
        }
        case "escape":
        case "q":
        case "C-c":
          return { state: st, effects: [{ type: "quit" }] };
        case "j":
        case "down":
        case "l":
        case "right":
        case "tab":
          return move(1);
        case "k":
        case "up":
        case "h":
        case "left":
        case "S-tab":
          return move(-1);
        default:
          return { state: st, effects: [] };
      }
    }
  }
}
