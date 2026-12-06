// A window's own chrome as rows, for runs outside Neovim: a rounded border with the title
// centred in the top border and the key legend in the bottom border (bright key, grey
// description, two spaces apart). Inside Neovim the float draws this instead. Pure.
import {
  DEFAULT_LEGEND_STYLE,
  footerFit,
  footerWidth,
  type LegendItem,
  type LegendStyle,
  legendDropOrder,
  type PriorityItem,
} from "../legend.ts";
import { fit, type Row, type Seg, width } from "../rows.ts";
import type { Theme } from "../theme.ts";

const bgOf = (t: Theme) => (t.transparent ? undefined : t.tokens.bg);

/** The level of a window: what colours its title and which glyph goes in front of it. */
export type Level = "plain" | "info" | "warn" | "danger" | "ok";

/** The token a level's title is drawn in. `plain` is the ordinary title colour. */
export const levelToken = (level: Level | undefined): "title" | "info" | "warn" | "danger" | "ok" =>
  level === undefined || level === "plain" ? "title" : level;

/** The glyphs of `setup({ icons })`; the default is what the Lua config ships. */
export type LevelIcons = Partial<Record<Level, string>>;
export const DEFAULT_ICONS: LevelIcons = { warn: "⚠", danger: "✖", info: "", ok: "" };

/** The title as drawn: the level's glyph, a space, the text. */
export function titleText(title: string, level: Level | undefined, icons: LevelIcons = DEFAULT_ICONS): string {
  const icon = level && level !== "plain" ? (icons[level] ?? "") : "";
  if (!icon) return title;
  return title ? `${icon} ${title}` : icon;
}

/** The legend as segments, ` key desc  key desc `, in the key and description tokens. */
function legendSegs(shown: readonly LegendItem[], t: Theme, separator: string): Seg[] {
  const k = t.tokens;
  const segs: Seg[] = [{ t: " " }];
  shown.forEach(([key, desc], i) => {
    segs.push({ t: key, fg: k.key, bold: true }, { t: ` ${desc}${i < shown.length - 1 ? separator : ""}`, fg: k.desc });
  });
  segs.push({ t: " " });
  return segs.map((s) => ({ ...s, fg: s.fg ?? k.desc }));
}

/** Segments centred in a border row of `w` columns, between the corner glyphs. */
function centred(segs: readonly Seg[], used: number, w: number, corners: readonly [string, string], t: Theme, centre = true): Row {
  const k = t.tokens;
  const inner = Math.max(0, w - 2);
  const left = centre ? Math.max(0, Math.floor((inner - used) / 2)) : 0;
  const right = Math.max(0, inner - used - left);
  return [{ t: `${corners[0]}${"─".repeat(left)}`, fg: k.border }, ...segs, { t: `${"─".repeat(right)}${corners[1]}`, fg: k.border }];
}

/** `── Title ──` laid across `w` columns with the corner glyphs at both ends; with `position: "top"` the legend follows the title. */
function topBorder(
  title: string,
  w: number,
  t: Theme,
  o: { level?: Level; icons?: LevelIcons; legend?: readonly PriorityItem[]; style: LegendStyle },
): Row {
  const k = t.tokens;
  const text = titleText(title, o.level, o.icons);
  const shownTitle = text ? ` ${text} ` : "";
  const titleSeg: Seg = { t: shownTitle, fg: k[levelToken(o.level)], bold: true };
  if (o.style.position !== "top" || !o.legend || o.legend.length === 0) {
    const inner = Math.max(0, w - 2);
    const tw = Math.min(width(shownTitle), inner);
    return centred([{ ...titleSeg, t: shownTitle.slice(0, Math.max(0, inner)) }], tw, w, ["╭", "╮"], t, o.style.centered !== false);
  }
  const shown = legendLine(o.legend, w, o.style, width(shownTitle));
  const segs = [titleSeg, ...(shown.length ? legendSegs(shown, t, o.style.separator) : [])];
  return centred(
    segs,
    width(shownTitle) + (shown.length ? footerWidth(shown, o.style.separator) : 0),
    w,
    ["╭", "╮"],
    t,
    o.style.centered !== false,
  );
}

/** The legend line for a window `w` wide: entries that fit, dropped by `legendDropOrder`. */
export function legendLine(
  items: readonly PriorityItem[],
  w: number,
  style: LegendStyle = DEFAULT_LEGEND_STYLE,
  reserved = 0,
): LegendItem[] {
  const raw = items.map((i) => [i.key, i.desc] as const);
  return footerFit(raw, w, legendDropOrder(items), style, reserved);
}

function bottomBorder(items: readonly PriorityItem[], w: number, t: Theme, style: LegendStyle): Row {
  if (style.position !== "bottom") return centred([], 0, w, ["╰", "╯"], t);
  const shown = legendLine(items, w, style);
  return centred(legendSegs(shown, t, style.separator), footerWidth(shown, style.separator) || 0, w, ["╰", "╯"], t);
}

/** `body` (exactly `h - 2` rows of `w - 2` columns) inside the border, with title and legend. */
export function chrome(
  body: readonly Row[],
  o: {
    w: number;
    h: number;
    title: string;
    legend: readonly PriorityItem[];
    theme: Theme;
    danger?: boolean;
    /** Colours the title and puts the level's glyph in front (`danger: true` is `level: "danger"`). */
    level?: Level;
    icons?: LevelIcons;
    /** How the legend is drawn (`setup({ legend })`). Default: the bottom border, two spaces, icons. */
    legendStyle?: LegendStyle;
  },
): Row[] {
  const { w, theme } = o;
  const k = theme.tokens;
  const bg = bgOf(theme);
  const style = o.legendStyle ?? DEFAULT_LEGEND_STYLE;
  const level = o.level ?? (o.danger ? "danger" : undefined);
  const out: Row[] = [fit(topBorder(o.title, w, theme, { level, icons: o.icons, legend: o.legend, style }), w, bg)];
  for (const r of body) out.push(fit([{ t: "│", fg: k.border }, ...fit(r, w - 2, bg), { t: "│", fg: k.border }], w, bg));
  out.push(fit(bottomBorder(o.legend, w, theme, style), w, bg));
  return out;
}
