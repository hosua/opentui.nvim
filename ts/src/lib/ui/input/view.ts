// Input as rows: prompt, the field with its caret, and one message line (the validation error in
// the danger colour, else the completion position). Pure.
import { clip, type Row } from "../../rows.ts";
import type { Theme } from "../../theme.ts";
import { padRows } from "../common.ts";
import { window } from "../edit.ts";
import { type InputState, shownError } from "./model.ts";

/** Masks a secret one character at a time. */
export const MASK = "•";

export function render(st: InputState, size: { w: number; h: number }, theme: Theme): Row[] {
  const k = theme.tokens;
  const rows: Row[] = [];
  const room = Math.max(1, size.w - 6);
  if (st.spec.prompt) rows.push([{ t: "  " }, { t: clip(st.spec.prompt, size.w - 4), fg: k.desc }]);
  const [before, caret, after] = window(st.buf, room, st.spec.secret ? () => MASK : undefined);
  rows.push([
    { t: "  " },
    { t: "› ", fg: k.key, bold: true },
    { t: before, fg: k.fg },
    { t: caret, fg: k.select_fg, bg: k.select_bg },
    { t: after, fg: k.fg },
  ]);
  const err = shownError(st);
  if (err) rows.push([{ t: "  " }, { t: clip(`✗ ${err}`, size.w - 4), fg: k.danger }]);
  else if (st.comp && st.comp.items.length === 0) rows.push([{ t: "  " }, { t: "no completions", fg: k.desc }]);
  else if (st.comp && st.comp.idx >= 0) {
    rows.push([{ t: "  " }, { t: clip(`⇥ ${st.comp.idx + 1}/${st.comp.items.length}`, size.w - 4), fg: k.desc }]);
  }
  // A blank row above keeps the field off the top border when there is room.
  return padRows(size.h > rows.length ? [[], ...rows] : rows, size.w, size.h, theme);
}

export const frameText = (st: InputState, size: { w: number; h: number }, theme: Theme): string =>
  render(st, size, theme)
    .map((r) => r.map((s) => s.t).join(""))
    .join("\n");
