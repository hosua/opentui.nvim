// Form as rows: one bulleted row per field (label, then the value drawn for its type), an error
// line under a field that cannot be kept, the cursor row as a band. Pure.

import { scrollTop } from "../../layout.ts";
import { clip, pad, type Row, type Seg, width } from "../../rows.ts";
import type { Theme } from "../../theme.ts";
import { bandRow, padRows } from "../common.ts";
import { window } from "../edit.ts";
import type { FieldSpec, FormState, Value } from "./model.ts";

export interface View {
  rows: Row[];
  /** Per body row, the field index it belongs to (for mouse clicks), or -1. */
  hits: number[];
}

/** The value as text, for the types that show plain text. */
export const shown = (f: FieldSpec, v: Value): string => (f.type === "toggle" ? (v ? "on" : "off") : String(v));

function valueSegs(f: FieldSpec, v: Value, t: Theme): Seg[] {
  const k = t.tokens;
  switch (f.type) {
    case "toggle":
      return v ? [{ t: "[x] on", fg: k.ok, meaning: true }] : [{ t: "[ ] off", fg: k.desc }];
    case "choice":
      return [
        { t: "‹ ", fg: k.desc },
        { t: String(v), fg: k.fg },
        { t: " ›", fg: k.desc },
      ];
    default:
      return [{ t: String(v) === "" ? "—" : String(v), fg: String(v) === "" ? k.desc : k.fg }];
  }
}

export function render(st: FormState, size: { w: number; h: number }, theme: Theme): View {
  const k = theme.tokens;
  const labelW = Math.max(1, ...st.spec.fields.map((f) => width(f.label)));
  type Line = { row: Row; field: number; selected: boolean };
  const lines: Line[] = [];
  let cursorLine = 0;
  st.spec.fields.forEach((f, i) => {
    const selected = i === st.cursor;
    const v = st.values[f.id] as Value;
    const head: Seg[] = [{ t: "  " }, { t: "• ", fg: k.bullet }, { t: pad(f.label, labelW), fg: k.label }, { t: "  " }];
    const used = 4 + labelW + 2;
    let body: Seg[];
    if (selected && st.edit) {
      const [before, caret, after] = window(st.edit, Math.max(2, size.w - used - 1));
      body = [
        { t: before, fg: k.fg },
        { t: caret, fg: k.select_fg, bg: k.select_bg },
        { t: after, fg: k.fg },
      ];
    } else {
      body = valueSegs(f, v, theme);
      const room = size.w - used - body.reduce((n, s) => n + width(s.t), 0) - 2;
      if (f.hint && room >= 3) body.push({ t: `  ${clip(f.hint, room)}`, fg: k.desc });
    }
    if (selected) cursorLine = lines.length;
    // While typing, the caret is the highlight: a band would hide it.
    lines.push({ row: [...head, ...body], field: i, selected: selected && !st.edit });
    const err = st.errors[f.id];
    if (err)
      lines.push({
        row: [{ t: " ".repeat(used) }, { t: clip(`✗ ${err}`, Math.max(1, size.w - used)), fg: k.danger }],
        field: i,
        selected: false,
      });
  });
  const top = scrollTop(cursorLine, lines.length, size.h);
  const slice = lines.slice(top, top + size.h);
  const rows = padRows(
    slice.map((l) => bandRow(l.row, l.selected, size.w, theme)),
    size.w,
    size.h,
    theme,
  );
  const hits = slice.map((l) => l.field);
  while (hits.length < size.h) hits.push(-1);
  return { rows, hits };
}

export const frameText = (st: FormState, size: { w: number; h: number }, theme: Theme): string =>
  render(st, size, theme)
    .rows.map((r) => r.map((s) => s.t).join(""))
    .join("\n");
