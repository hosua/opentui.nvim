// Input: one line of text. ⏎ submits, Esc cancels, ⇥ completes (Lua answers with candidates),
// and a validate callback in Lua puts an error line under the field and blocks the submit.
// State and pure reducer; no React, no I/O.
import type { PriorityItem } from "../../legend.ts";
import type { DialogEffect, PatchOp } from "../common.ts";
import { type Buf, bufOf, editKey } from "../edit.ts";

export interface InputSpec {
  kind: "input";
  id: string;
  title?: string;
  /** The spec's `keys` (chords only: a plain key is typed into the field). */
  keys?: import("../useDialog.ts").DialogKey[];
  prompt?: string;
  default?: string;
  secret?: boolean;
  has_validate?: boolean;
  has_complete?: boolean;
  /** Earlier entries, newest first: ↑ steps back through them, ↓ forward again. */
  history?: string[];
}

/** Candidates for the text that was in the field when ⇥ was first pressed. */
export interface Comp {
  base: string;
  items: string[];
  /** The one applied now; -1 while none is. */
  idx: number;
}

export interface InputState {
  spec: InputSpec;
  buf: Buf;
  /** The last validation result, and the text it was for. */
  error: { text: string; message: string } | null;
  comp: Comp | null;
  /** A completion request is out. */
  waiting: boolean;
  /** Where ↑/↓ stand in the history (`idx`), and the text typed before the first ↑ (`draft`). */
  hist: { idx: number; draft: string } | null;
}
export type InputAction =
  | { type: "key"; key: string }
  | { type: "click"; index: number; select?: boolean }
  | { type: "page"; rows: number }
  | { type: "patch"; ops: PatchOp[] };

export const initState = (spec: InputSpec): InputState => ({
  spec,
  buf: bufOf(spec.default ?? ""),
  error: null,
  comp: null,
  waiting: false,
  hist: null,
});

/** The error shown now: the last validation, as long as it is about some text (it stays while the next check is on its way). */
export const shownError = (st: InputState): string | null => st.error?.message ?? null;
/** Whether ⏎ is refused: the current text is the one validation just rejected. */
export const blocked = (st: InputState): boolean => st.error !== null && st.error.text === st.buf.text;

export function legendOf(spec: InputSpec): PriorityItem[] {
  const out: PriorityItem[] = [{ key: "enter", desc: "submit", priority: 1 }];
  if (spec.has_complete && !spec.secret) out.push({ key: "tab/S-tab", desc: "complete", priority: 2 });
  if ((spec.history?.length ?? 0) > 0 && !spec.secret) out.push({ key: "up/down", desc: "history", priority: 3 });
  out.push({ key: "esc", desc: "cancel", priority: 0 });
  return out;
}

function complete(st: InputState, dir: 1 | -1): { state: InputState; effects: DialogEffect[] } {
  if (!st.spec.has_complete || st.spec.secret) return { state: st, effects: [] };
  const c = st.comp;
  if (!c) {
    if (st.waiting) return { state: st, effects: [] };
    return { state: { ...st, waiting: true }, effects: [{ type: "event", event: { action: "complete", value: st.buf.text } }] };
  }
  if (c.items.length === 0) return { state: st, effects: [] };
  const idx = c.idx < 0 ? (dir === 1 ? 0 : c.items.length - 1) : (c.idx + dir + c.items.length) % c.items.length;
  const text = c.items[idx] as string;
  // The text changed without a key, so the validation of the new text is asked for here.
  const effects: DialogEffect[] = st.spec.has_validate ? [{ type: "event", event: { action: "change", value: text } }] : [];
  return { state: { ...st, comp: { ...c, idx }, buf: bufOf(text) }, effects };
}

/** ↑ (`dir` 1) goes to an older entry, ↓ to a newer one, and past the newest back to what was typed. */
function walk(st: InputState, dir: 1 | -1): { state: InputState; effects: DialogEffect[] } {
  const h = st.spec.history ?? [];
  if (h.length === 0 || st.spec.secret) return { state: st, effects: [] };
  const at = st.hist?.idx ?? -1;
  const idx = Math.max(-1, Math.min(at + dir, h.length - 1));
  if (idx === at) return { state: st, effects: [] };
  const draft = st.hist?.draft ?? st.buf.text;
  const text = idx < 0 ? draft : (h[idx] as string);
  const effects: DialogEffect[] = st.spec.has_validate ? [{ type: "event", event: { action: "change", value: text } }] : [];
  return { state: { ...st, buf: bufOf(text), comp: null, waiting: false, hist: idx < 0 ? null : { idx, draft } }, effects };
}

function applyPatch(st: InputState, ops: PatchOp[]): { state: InputState; effects: DialogEffect[] } {
  let next = st;
  const effects: DialogEffect[] = [];
  for (const op of ops) {
    const v = op.value as Record<string, unknown> | null;
    if (op.path === "error" && v && typeof v.text === "string") {
      next = { ...next, error: typeof v.message === "string" && v.message !== "" ? { text: v.text, message: v.message } : null };
    } else if (op.path === "completions" && v && typeof v.base === "string" && Array.isArray(v.items)) {
      // Only an answer about what is in the field now; anything older is stale.
      if (v.base !== next.buf.text || !next.waiting) continue;
      const items = v.items.filter((x): x is string => typeof x === "string");
      next = { ...next, waiting: false, comp: { base: v.base, items, idx: -1 } };
      if (items.length > 0) {
        const r = complete(next, 1);
        next = r.state;
        effects.push(...r.effects);
      }
    }
  }
  return { state: next, effects };
}

export function reduce(st: InputState, a: InputAction): { state: InputState; effects: DialogEffect[] } {
  switch (a.type) {
    case "page":
    case "click":
      return { state: st, effects: [] };
    case "patch":
      return applyPatch(st, a.ops);
    case "key": {
      switch (a.key) {
        case "escape":
          return { state: st, effects: [{ type: "quit" }] };
        case "return":
          if (blocked(st)) return { state: st, effects: [] };
          return { state: st, effects: [{ type: "event", event: { action: "submit", value: st.buf.text } }] };
        case "tab":
          return complete(st, 1);
        case "S-tab":
          return complete(st, -1);
        case "up":
          return walk(st, 1);
        case "down":
          return walk(st, -1);
      }
      const buf = editKey(st.buf, a.key);
      if (!buf) return { state: st, effects: [] };
      const changed = buf.text !== st.buf.text;
      const state: InputState = changed ? { ...st, buf, comp: null, waiting: false, hist: null } : { ...st, buf };
      const effects: DialogEffect[] =
        changed && st.spec.has_validate ? [{ type: "event", event: { action: "change", value: buf.text } }] : [];
      return { state, effects };
    }
  }
}
