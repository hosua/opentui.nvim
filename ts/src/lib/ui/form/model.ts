// Form: a stack of fields (text, toggle, choice, number), one value each. A toggle flips and a
// choice cycles on ⏎ or ␣; a text or number field edits in place (⏎ starts, ⏎ keeps, Esc drops).
// ^S submits. Changes and the submit go to Lua as events. State and pure reducer; no React.
import type { PriorityItem } from "../../legend.ts";
import type { DialogEffect, PatchOp } from "../common.ts";
import { type Buf, bufOf, editKey } from "../edit.ts";

export type FieldType = "text" | "toggle" | "choice" | "number";
export type Value = string | number | boolean;

export interface FieldSpec {
  id: string;
  label: string;
  type: FieldType;
  value?: Value;
  /** Choices of a `choice` field. */
  choices?: string[];
  /** A dim note after the value. */
  hint?: string;
  min?: number;
  max?: number;
}
export interface FormSpec {
  kind: "form";
  id: string;
  title?: string;
  /** The spec's `keys` (chords only: a text field takes plain keys). */
  keys?: import("../useDialog.ts").DialogKey[];
  fields: FieldSpec[];
}
export interface FormState {
  spec: FormSpec;
  values: Record<string, Value>;
  /** Index of the field under the cursor. */
  cursor: number;
  /** The text being typed into the field under the cursor, or null. */
  edit: Buf | null;
  /** Why the field cannot be kept as typed, by field id. */
  errors: Record<string, string>;
}
export type FormAction =
  | { type: "key"; key: string }
  | { type: "click"; index: number; select?: boolean }
  | { type: "page"; rows: number }
  | { type: "patch"; ops: PatchOp[] };

export function initialValue(f: FieldSpec): Value {
  switch (f.type) {
    case "toggle":
      return f.value === true;
    case "choice":
      return typeof f.value === "string" ? f.value : (f.choices?.[0] ?? "");
    case "number":
      return typeof f.value === "number" ? f.value : 0;
    default:
      return typeof f.value === "string" ? f.value : "";
  }
}

export function initState(spec: FormSpec): FormState {
  const values: Record<string, Value> = {};
  for (const f of spec.fields) values[f.id] = initialValue(f);
  return { spec, values, cursor: 0, edit: null, errors: {} };
}

/** The number a text means, or why it is not one. */
export function parseNumber(text: string, f: Pick<FieldSpec, "min" | "max">): { ok: true; value: number } | { ok: false; error: string } {
  const t = text.trim();
  if (t === "" || !/^[+-]?(\d+\.?\d*|\.\d+)(e[+-]?\d+)?$/i.test(t)) return { ok: false, error: "not a number" };
  const n = Number(t);
  if (f.min !== undefined && n < f.min) return { ok: false, error: `at least ${f.min}` };
  if (f.max !== undefined && n > f.max) return { ok: false, error: `at most ${f.max}` };
  return { ok: true, value: n };
}

export function legendOf(st: FormState): PriorityItem[] {
  if (st.edit) {
    return [
      { key: "enter", desc: "keep", priority: 1 },
      { key: "C-s", desc: "submit", priority: 2 },
      { key: "esc", desc: "undo", priority: 0 },
    ];
  }
  const f = st.spec.fields[st.cursor];
  const act = f?.type === "toggle" ? "toggle" : f?.type === "choice" ? "next" : "edit";
  return [
    { key: "j/k", desc: "move", priority: 3 },
    { key: "enter/space", desc: act, priority: 1 },
    ...(f?.type === "choice" ? [{ key: "h/l", desc: "cycle", priority: 2 }] : []),
    { key: "C-s", desc: "submit", priority: 1 },
    { key: "esc/q", desc: "cancel", priority: 0 },
  ];
}

const change = (id: string, value: Value): DialogEffect => ({ type: "event", event: { action: "change", row: id, value } });

function cycle(f: FieldSpec, cur: Value, dir: 1 | -1): Value {
  const cs = f.choices ?? [];
  if (cs.length === 0) return cur;
  const i = cs.indexOf(cur as string);
  return cs[(i + dir + cs.length) % cs.length] as string;
}

/** Flip or cycle the field under the cursor; for text and number, start editing. */
function activate(st: FormState, dir: 1 | -1 = 1): { state: FormState; effects: DialogEffect[] } {
  const f = st.spec.fields[st.cursor];
  if (!f) return { state: st, effects: [] };
  const cur = st.values[f.id] as Value;
  if (f.type === "toggle" || f.type === "choice") {
    const value = f.type === "toggle" ? !cur : cycle(f, cur, dir);
    return { state: { ...st, values: { ...st.values, [f.id]: value } }, effects: [change(f.id, value)] };
  }
  return { state: { ...st, edit: bufOf(String(cur)) }, effects: [] };
}

/** ⏎ in edit mode: keep what was typed when it is valid, else stay and say why. */
function commit(st: FormState): { state: FormState; effects: DialogEffect[]; ok: boolean } {
  const f = st.spec.fields[st.cursor];
  if (!f || !st.edit) return { state: st, effects: [], ok: true };
  let value: Value = st.edit.text;
  if (f.type === "number") {
    const r = parseNumber(st.edit.text, f);
    if (!r.ok) return { state: { ...st, errors: { ...st.errors, [f.id]: r.error } }, effects: [], ok: false };
    value = r.value;
  }
  const { [f.id]: _gone, ...errors } = st.errors;
  const changed = st.values[f.id] !== value;
  return {
    state: { ...st, values: { ...st.values, [f.id]: value }, edit: null, errors },
    effects: changed ? [change(f.id, value)] : [],
    ok: true,
  };
}

const submit = (st: FormState): DialogEffect => ({ type: "event", event: { action: "submit", value: st.values } });

export function reduce(st: FormState, a: FormAction): { state: FormState; effects: DialogEffect[] } {
  const n = st.spec.fields.length;
  const to = (i: number): FormState => ({ ...st, cursor: Math.max(0, Math.min(n - 1, i)) });
  switch (a.type) {
    case "page":
      return { state: st, effects: [] };
    case "patch": {
      // `values`: { id: value } sets fields from Lua; anything unknown is ignored.
      let values = st.values;
      for (const op of a.ops) {
        if (op.path !== "values" || !op.value || typeof op.value !== "object") continue;
        for (const f of st.spec.fields) {
          const v = (op.value as Record<string, unknown>)[f.id];
          if (v !== undefined) values = { ...values, [f.id]: initialValue({ ...f, value: v as Value }) };
        }
      }
      return { state: { ...st, values }, effects: [] };
    }
    case "click": {
      if (st.edit) return { state: st, effects: [] };
      const moved = to(a.index);
      return a.select ? activate(moved) : { state: moved, effects: [] };
    }
    case "key": {
      if (st.edit) {
        switch (a.key) {
          case "escape": {
            const f = st.spec.fields[st.cursor];
            const { [f?.id ?? ""]: _gone, ...errors } = st.errors;
            return { state: { ...st, edit: null, errors }, effects: [] };
          }
          case "return": {
            const r = commit(st);
            return { state: r.state, effects: r.effects };
          }
          case "C-s": {
            const r = commit(st);
            return { state: r.state, effects: r.ok ? [...r.effects, submit(r.state)] : [] };
          }
        }
        const buf = editKey(st.edit, a.key);
        if (!buf) return { state: st, effects: [] };
        const f = st.spec.fields[st.cursor];
        const { [f?.id ?? ""]: _gone, ...errors } = st.errors;
        return { state: { ...st, edit: buf, errors }, effects: [] };
      }
      switch (a.key) {
        case "escape":
        case "q":
          return { state: st, effects: [{ type: "quit" }] };
        case "C-s":
          return { state: st, effects: [submit(st)] };
        // Only what the legend lists: j/k, with the arrows as their aliases.
        case "j":
        case "down":
          return { state: to(st.cursor + 1), effects: [] };
        case "k":
        case "up":
          return { state: to(st.cursor - 1), effects: [] };
        case "return":
        case "space":
          return activate(st, 1);
        case "l":
        case "right":
          return st.spec.fields[st.cursor]?.type === "choice" ? activate(st, 1) : { state: st, effects: [] };
        case "h":
        case "left":
          return st.spec.fields[st.cursor]?.type === "choice" ? activate(st, -1) : { state: st, effects: [] };
        default:
          return { state: st, effects: [] };
      }
    }
  }
}
