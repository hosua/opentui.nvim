// Confirm as rows: the lines, then one row per choice with the selected one as a band.
// Pure; this is what the frame snapshots assert on.
import { clip, type Row, type Seg, width } from "../../rows.ts";
import type { Theme } from "../../theme.ts";
import { bandRow, padRows } from "../common.ts";
import { type ConfirmState, isDanger, overflows } from "./model.ts";

export interface View {
  /** Exactly `size.h` rows of `size.w` columns. */
  rows: Row[];
  /** The row each choice is on, for mouse clicks. */
  choiceRows: number[];
}

/** The key as the row shows it: a plain character keeps its case (`Y` is not `y`), `<Space>` reads `space`. */
export const shownKey = (key: string): string => (/^<(.+)>$/.test(key) ? key.replace(/^<(.+)>$/, "$1").toLowerCase() : key);

export function render(st: ConfirmState, size: { w: number; h: number }, theme: Theme): View {
  const k = theme.tokens;
  const lines = st.spec.lines ?? [];
  const nChoices = st.spec.choices.length;
  const spare = size.h - nChoices - lines.length;
  // lines that do not fit scroll (j/k); the window's own size decides, not the state's last page
  const room = Math.max(1, size.h - nChoices);
  const scroll = Math.max(0, Math.min(st.scroll, lines.length - room));
  const shownLines = spare < 0 || overflows(st.spec, size.h) ? lines.slice(scroll, scroll + room) : lines;
  const blankAfter = spare >= 1 && shownLines.length > 0 ? 1 : 0;
  const blankBefore = spare >= 2 ? 1 : 0;
  const rows: Row[] = [];
  for (let i = 0; i < blankBefore; i++) rows.push([]);
  for (const l of shownLines) rows.push([{ t: "  " }, { t: clip(l, Math.max(1, size.w - 4)), fg: k.fg }]);
  for (let i = 0; i < blankAfter; i++) rows.push([]);
  const choiceRows: number[] = [];
  const keyW = Math.max(1, ...st.spec.choices.map((c) => width(shownKey(c.key))));
  st.spec.choices.forEach((c, i) => {
    const danger = isDanger(st.spec, c);
    const shown = shownKey(c.key);
    const segs: Seg[] = [
      { t: "  " },
      { t: `${shown}${" ".repeat(keyW - width(shown))}`, fg: danger ? k.danger : k.key, bold: true, meaning: danger },
      { t: "  " },
      { t: clip(c.label, Math.max(1, size.w - keyW - 6)), fg: danger ? k.danger : k.label, meaning: danger },
    ];
    choiceRows.push(rows.length);
    rows.push(bandRow(segs, i === st.cursor, size.w, theme));
  });
  return { rows: padRows(rows, size.w, size.h, theme), choiceRows };
}

export const frameText = (st: ConfirmState, size: { w: number; h: number }, theme: Theme): string =>
  render(st, size, theme)
    .rows.map((r) => r.map((s) => s.t).join(""))
    .join("\n");
