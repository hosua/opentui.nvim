// What the dialog widgets (Confirm, Input, Form) and SectionList share: the effects a widget asks
// for, the selection band, and the patch shape. Pure.
import { fit, type Row } from "../rows.ts";
import { contrast, type Theme } from "../theme.ts";
import type { Effect } from "./section_list/model.ts";

/** What a dialog asks its host for: an event for Lua, or to end the window (a cancel). */
export type DialogEffect = { type: "event"; event: { action: string; row?: string; value?: unknown } } | { type: "quit" };
/** Every effect a widget can produce; the host forwards events and ends on `quit`. */
export type AnyEffect = Effect | DialogEffect;

export interface PatchOp {
  path: string;
  value: unknown;
}

export const bgOf = (t: Theme) => (t.transparent ? undefined : t.tokens.bg);

/**
 * One row at `w` columns. When selected, everything is `select_fg` on `select_bg`; only a segment
 * marked `meaning` keeps its own colour, and only where that colour still reads on the band.
 */
export function bandRow(row: Row, selected: boolean, w: number, theme: Theme): Row {
  const k = theme.tokens;
  const bg = bgOf(theme);
  if (!selected)
    return fit(
      row.map(({ meaning: _m, ...s }) => ({ ...s, fg: s.fg ?? k.fg })),
      w,
      bg,
    );
  return fit(
    row.map(({ meaning, ...s }) => ({
      ...s,
      fg: meaning && s.fg !== undefined && contrast(s.fg, k.select_bg) >= theme.minContrast ? s.fg : k.select_fg,
    })),
    w,
    k.select_bg,
  ).map((s) => ({ ...s, fg: s.fg ?? k.select_fg, bg: k.select_bg }));
}

/** The window height a dialog's rows need when they are laid out in order: first `h` rows, padded. */
export function padRows(rows: Row[], w: number, h: number, theme: Theme): Row[] {
  const out = rows.slice(0, h).map((r) => fit(r, w, bgOf(theme)));
  while (out.length < h) out.push(fit([], w, bgOf(theme)));
  return out;
}
