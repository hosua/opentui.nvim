// The preview pane as rows: lines, a highlighted file slice, or a diff. Pure; frame tests assert
// on it. Diff lines are coloured by the diff tokens (`add`, `remove`, `hunk`; they fall back to ok, danger and info), so
// they follow the theme like everything else.
import { clip, fit, type Row, width } from "../../rows.ts";
import type { Theme } from "../../theme.ts";
import { tokenColor } from "../../theme.ts";
import { highlight } from "./highlight.ts";
import { markdownRows } from "./markdown.ts";
import { bodyHeight, cleanLine, type PreviewContent, type PvState, titleOf } from "./model.ts";

const bgOf = (t: Theme) => (t.transparent ? undefined : t.tokens.bg);

/** One diff line as a row. */
export function diffRow(line: string, t: Theme): Row {
  const k = t.tokens;
  if (line.startsWith("+++") || line.startsWith("---") || line.startsWith("diff ") || line.startsWith("index "))
    return [{ t: line, fg: k.section, bold: true }];
  if (line.startsWith("@@")) return [{ t: line, fg: k.hunk }];
  if (line.startsWith("+")) return [{ t: line, fg: k.add }];
  if (line.startsWith("-")) return [{ t: line, fg: k.remove }];
  return [{ t: line, fg: k.fg }];
}

function note(text: string, fg: string, w: number, bg: string | undefined): Row {
  return fit([{ t: `  ${clip(text, Math.max(1, w - 2))}`, fg }], w, bg);
}

/** The pane's header: what the preview is of. Only drawn for a pane beside the list. */
export function headerRow(pv: PvState, w: number, t: Theme): Row {
  const k = t.tokens;
  const title = titleOf(pv);
  return fit([{ t: ` ${clip(title, Math.max(1, w - 2))}`, fg: k.section, bold: true }], w, bgOf(t));
}

export function bodyRows(pv: PvState, w: number, h: number, t: Theme): Row[] {
  const k = t.tokens;
  const bg = bgOf(t);
  const c: PreviewContent | undefined = pv.content;
  if (pv.row === undefined) return [note("Nothing selected", k.desc, w, bg)];
  if (!c || c.row !== pv.row) return [note("Loading…", k.desc, w, bg)];
  if (c.kind === "loading") return [note("Loading…", k.desc, w, bg)];
  if (c.kind === "error") return [note(c.message ?? "Preview failed", k.warn, w, bg)];
  if (c.kind === "styled" && c.segs && c.segs.length > 0) {
    const from = Math.min(pv.scroll, Math.max(0, c.segs.length - h));
    return c.segs.slice(from, from + h).map((segs) =>
      fit(
        segs.map((s) => ({ t: cleanLine(s.t), fg: s.hl ? tokenColor(t, s.hl, "fg") : k.fg })),
        w,
        bg,
      ),
    );
  }
  const lines = (c.lines ?? []).map(cleanLine);
  if (c.kind === "empty" || (lines.length === 0 && c.kind !== "styled")) return [note(c.message ?? "Nothing to preview", k.desc, w, bg)];
  const from = Math.min(pv.scroll, Math.max(0, lines.length - h));
  const shown = lines.slice(from, from + h);
  if (c.kind === "diff") return shown.map((l) => fit(diffRow(l, t), w, bg));
  if (c.kind === "markdown")
    return markdownRows(lines, k)
      .slice(from, from + h)
      .map((r) => fit(r, w, bg));
  const coloured = c.kind === "code" ? highlight(shown, c.lang, k) : null;
  return shown.map((l, i) => fit(coloured?.[i] ?? [{ t: l, fg: k.fg }], w, bg));
}

/** The pane at `size`: `h` rows of `w` columns. */
export function paneRows(pv: PvState, pane: { size: { w: number; h: number }; position: "right" | "bottom" }, t: Theme): Row[] {
  const { w, h } = pane.size;
  const bg = bgOf(t);
  const out: Row[] = [];
  if (pane.position === "right") out.push(headerRow(pv, w, t));
  out.push(...bodyRows(pv, w, bodyHeight(pane), t));
  while (out.length < h) out.push(fit([], w, bg));
  return out.slice(0, h);
}

/** The divider row of a bottom pane: a rule with the title in it. */
export function dividerRow(pv: PvState, w: number, t: Theme): Row {
  const k = t.tokens;
  const title = titleOf(pv);
  const label = ` ${clip(title, Math.max(1, w - 6))} `;
  return fit(
    [
      { t: "──", fg: k.border },
      { t: label, fg: k.section, bold: true },
      { t: "─".repeat(Math.max(0, w - 2 - width(label))), fg: k.border },
    ],
    w,
    bgOf(t),
  );
}
