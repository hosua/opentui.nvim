// The key legend: [key, description] pairs, laid out in aligned columns. Only the
// generic legends live here; an app keeps its own mode-specific lists.
import { appendFileSync } from "node:fs";

export type LegendItem = readonly [key: string, desc: string];

/** Vim-like list navigation, as handled by nav.ts. */
export const NAV: LegendItem[] = [
  ["j k", "move"],
  ["gg G Home End", "first, last"],
  ["^d ^u PgUp PgDn", "half page"],
  ["^f ^b", "page"],
  ["1-9", "count"],
  ["/ n N", "search"],
  ["q esc", "quit"],
];

export const PICKER: LegendItem[] = [
  ["type", "filter"],
  ["^n ^p", "choose"],
  ["up down", "choose"],
  ["enter", "select"],
  ["esc", "cancel"],
];

export const INPUT: LegendItem[] = [
  ["type", "text"],
  ["enter", "accept"],
  ["esc", "cancel"],
];

export const YES_NO: LegendItem[] = [
  ["y", "yes"],
  ["n esc", "no"],
];

export const OPTIONS: LegendItem[] = [
  ["j k", "row"],
  ["h l", "change value"],
  ["esc", "close"],
];

export const ANY_KEY: LegendItem[] = [["any key", "close"]];

/** Width of one legend cell: padded key, a space, the longest description, two spaces of air. */
export function cellWidth(items: readonly LegendItem[]): number {
  const keyW = Math.max(...items.map(([k]) => k.length));
  return keyW + 1 + Math.max(...items.map(([, d]) => d.length)) + 2;
}

export interface LegendGrid {
  cols: number;
  rows: number;
  cell: number;
  /** rows[r][c] is the item shown there, or undefined for a blank cell. */
  cells: (LegendItem | undefined)[][];
  keyWidth: number;
}

/** Fill column by column so related keys stay together, like a vim :help list. */
export function grid(items: readonly LegendItem[], width: number, minRows = 0): LegendGrid {
  const cell = cellWidth(items);
  const cols = Math.max(1, Math.min(items.length, Math.floor(width / cell)));
  const rows = Math.max(Math.ceil(items.length / cols), minRows);
  const cells: (LegendItem | undefined)[][] = Array.from({ length: rows }, () => Array<LegendItem | undefined>(cols).fill(undefined));
  items.forEach((it, i) => {
    const r = i % rows;
    const c = Math.floor(i / rows);
    const row = cells[r];
    if (row && c < cols) row[c] = it;
  });
  return { cols, rows, cell, cells, keyWidth: Math.max(...items.map(([k]) => k.length)) };
}

/** The env var the Lua side sets: the file a running app writes its current legend to. */
export const LEGEND_ENV = "OPENTUI_NVIM_LEGEND";

/**
 * Show `items` in the nvim float's footer (the key legend in the window's border). Appends
 * one JSON line to $OPENTUI_NVIM_LEGEND; the last line wins. Call it again whenever the keys
 * change (a new mode, a popup). Does nothing outside an nvim float. Returns whether it wrote.
 */
export function publishLegend(items: readonly LegendItem[], env: Record<string, string | undefined> = process.env): boolean {
  const file = env[LEGEND_ENV];
  if (!file) return false;
  try {
    appendFileSync(file, `${JSON.stringify(items.map(([k, d]) => [k, d]))}\n`);
    return true;
  } catch {
    return false;
  }
}

const ICONS: Record<string, string> = {
  enter: "⏎",
  space: "␣",
  tab: "⇥",
  backspace: "⌫",
  "S-enter": "⇧⏎",
  "S-tab": "⇧⇥",
  "S-down": "⇧↓",
  "S-up": "⇧↑",
  up: "↑",
  down: "↓",
  left: "←",
  right: "→",
};

/** Key text for a float's footer: icons for Enter, Space and the arrows, never `<CR>` or `<Space>`. */
export function footerKey(key: string): string {
  return key
    .split(" ")
    .map((word) =>
      word
        .split("/")
        .map((k) => ICONS[k] ?? k)
        .join("/"),
    )
    .join(" ");
}

/**
 * How a legend is drawn: `setup({ legend })` on the Lua side, sent in `mount`. The house style is
 * the default, not a rule: `position` puts the legend in the bottom border, the top border (after
 * the title) or nowhere; `separator` goes between two entries; `icons` writes keys as ⏎ ␣ or as names.
 */
export interface LegendStyle {
  position: "bottom" | "top" | "none";
  separator: string;
  icons: boolean;
  /** `rules.centered_title`: false draws the title at the left of the top border. Absent: centred. */
  centered?: boolean;
}
export const DEFAULT_LEGEND_STYLE: LegendStyle = { position: "bottom", separator: "  ", icons: true };

/**
 * The legend style a `mount` message carries; anything missing or invalid is the default. `rules` is
 * `settings.rules` of the same message: `centered_title = false` turns the title to the left.
 */
export function legendStyleFromMount(v: unknown, rules?: unknown): LegendStyle {
  const m = (v && typeof v === "object" ? v : {}) as Record<string, unknown>;
  const position = m.position === "top" || m.position === "none" || m.position === "bottom" ? m.position : DEFAULT_LEGEND_STYLE.position;
  const style: LegendStyle = {
    position,
    separator: typeof m.separator === "string" ? m.separator : DEFAULT_LEGEND_STYLE.separator,
    icons: typeof m.icons === "boolean" ? m.icons : DEFAULT_LEGEND_STYLE.icons,
  };
  const r = (rules && typeof rules === "object" ? rules : {}) as Record<string, unknown>;
  if (r.centered_title === false) style.centered = false;
  return style;
}

const NAMES: ReadonlyArray<readonly [string, string]> = [
  ["⇧⏎", "S-Enter"],
  ["⇧⇥", "S-Tab"],
  ["⇧↓", "S-Down"],
  ["⇧↑", "S-Up"],
  ["⏎", "Enter"],
  ["␣", "Space"],
  ["⇥", "Tab"],
  ["⌫", "BS"],
  ["↑", "Up"],
  ["↓", "Down"],
  ["←", "Left"],
  ["→", "Right"],
];

/** A footer key (already an icon) written per the style: names when `icons` is off. */
export function styleKey(key: string, icons: boolean): string {
  if (icons) return key;
  return NAMES.reduce((k, [icon, name]) => k.split(icon).join(name), key);
}

/** The items a float's footer shows for a legend: the same keys, written with icons. */
export const footerItems = (items: readonly LegendItem[]): LegendItem[] => items.map(([k, d]) => [footerKey(k), d]);

/** Display cells the float's footer needs: ` key desc  key desc ` (popup.nvim's footer). */
export function footerWidth(items: readonly LegendItem[], separator = DEFAULT_LEGEND_STYLE.separator): number {
  if (items.length === 0) return 0;
  const cells = items.reduce((n, [k, d]) => n + Bun.stringWidth(k) + 1 + Bun.stringWidth(d), 0);
  return cells + Bun.stringWidth(separator) * (items.length - 1) + 2;
}

/** A legend entry with the priority a window gives it: higher drops first, 0 never drops. */
export interface PriorityItem {
  key: string;
  desc: string;
  priority?: number;
}

/** The close entry: `q`, or `q/Esc` in a window that also closes on Esc. It never drops. */
export const isQuit = (key: string): boolean => key === "q" || key === "q/Esc";

// TODO(owner): decide which keys disappear first when the window is narrow
/** Keys in the order they leave a legend that does not fit, first to go first. Never `q`/priority 0. */
export function legendDropOrder(items: readonly PriorityItem[]): string[] {
  return items
    .map((it, i) => ({ key: it.key, p: it.priority ?? 1, i }))
    .filter((x) => x.p > 0 && !isQuit(x.key))
    .sort((a, b) => b.p - a.p || b.i - a.i)
    .map((x) => x.key);
}

/**
 * The entries of `items` that fit a float `cols` cells wide, in their original order, with keys
 * written as icons. The footer line sits between the border corners with a cell of padding on
 * each side, so the budget is `cols - 4`. Entries named in `dropOrder` (by key text before icons)
 * go first, in that order; the rest go from the end backwards. The last entry (quit, cancel,
 * close) and any `q` entry are never dropped. Pure.
 */
export function footerFit(
  items: readonly LegendItem[],
  cols: number,
  dropOrder: readonly string[] = [],
  style: LegendStyle = DEFAULT_LEGEND_STYLE,
  /** Cells the legend shares its row with (the title, with `position: "top"`). */
  reserved = 0,
): LegendItem[] {
  const budget = Math.max(0, cols - 4 - reserved);
  const keep = (i: number) => i === items.length - 1 || isQuit(items[i]?.[0] ?? "");
  const order = dropOrder.flatMap((k) => items.map((it, i) => (it[0] === k && !keep(i) ? i : -1)).filter((i) => i >= 0));
  for (let i = items.length - 1; i >= 0; i--) if (!keep(i) && !order.includes(i)) order.push(i);
  const shown = new Set(items.map((_, i) => i));
  const list = (): LegendItem[] =>
    footerItems(items.filter((_, i) => shown.has(i))).map(([k, d]) => [styleKey(k, style.icons), d] as const);
  for (const i of order) {
    if (footerWidth(list(), style.separator) <= budget) break;
    shown.delete(i);
  }
  return list();
}
