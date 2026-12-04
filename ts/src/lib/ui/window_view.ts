// A window's own chrome as rows, for runs outside Neovim: a rounded border with the title
// centred in the top border and the key legend in the bottom border (bright key, grey
// description, two spaces apart). Inside Neovim the float draws this instead. Pure.
import { footerFit, footerWidth, type LegendItem, legendDropOrder, type PriorityItem } from "../legend.ts";
import { fit, type Row, type Seg, width } from "../rows.ts";
import type { Theme } from "../theme.ts";

const bgOf = (t: Theme) => (t.transparent ? undefined : t.tokens.bg);

/** `── Title ──` laid across `w` columns with the corner glyphs at both ends. */
function topBorder(title: string, w: number, t: Theme, danger = false): Row {
  const k = t.tokens;
  const inner = Math.max(0, w - 2);
  const text = title ? ` ${title} ` : "";
  const tw = Math.min(width(text), inner);
  const left = Math.floor((inner - tw) / 2);
  const right = inner - tw - left;
  return [
    { t: `╭${"─".repeat(left)}`, fg: k.border },
    { t: text.slice(0, Math.max(0, inner)), fg: danger ? k.danger : k.title, bold: true },
    { t: `${"─".repeat(right)}╮`, fg: k.border },
  ];
}

/** The legend line for a window `w` wide: entries that fit, dropped by `legendDropOrder`. */
export function legendLine(items: readonly PriorityItem[], w: number): LegendItem[] {
  const raw = items.map((i) => [i.key, i.desc] as const);
  return footerFit(raw, w, legendDropOrder(items));
}

function bottomBorder(items: readonly PriorityItem[], w: number, t: Theme): Row {
  const k = t.tokens;
  const shown = legendLine(items, w);
  const segs: Seg[] = [{ t: " " }];
  shown.forEach(([key, desc], i) => {
    segs.push({ t: key, fg: k.key, bold: true }, { t: ` ${desc}${i < shown.length - 1 ? "  " : ""}`, fg: k.desc });
  });
  segs.push({ t: " " });
  const used = footerWidth(shown) || 0;
  const inner = Math.max(0, w - 2);
  const left = Math.floor((inner - used) / 2);
  const right = Math.max(0, inner - used - left);
  return [
    { t: `╰${"─".repeat(Math.max(0, left))}`, fg: k.border },
    ...segs.map((s) => ({ ...s, fg: s.fg ?? k.desc })),
    { t: `${"─".repeat(right)}╯`, fg: k.border },
  ];
}

/** `body` (exactly `h - 2` rows of `w - 2` columns) inside the border, with title and legend. */
export function chrome(
  body: readonly Row[],
  o: { w: number; h: number; title: string; legend: readonly PriorityItem[]; theme: Theme; danger?: boolean },
): Row[] {
  const { w, theme } = o;
  const k = theme.tokens;
  const bg = bgOf(theme);
  const out: Row[] = [fit(topBorder(o.title, w, theme, o.danger), w, bg)];
  for (const r of body) out.push(fit([{ t: "│", fg: k.border }, ...fit(r, w - 2, bg), { t: "│", fg: k.border }], w, bg));
  out.push(fit(bottomBorder(o.legend, w, theme), w, bg));
  return out;
}
