// The key legend: [key, description] pairs, laid out in aligned columns. Only the
// generic legends live here; an app keeps its own mode-specific lists.
import { appendFileSync } from "node:fs";

export type LegendItem = readonly [key: string, desc: string];

/** Vim-like list navigation, as handled by nav.ts. */
export const NAV: LegendItem[] = [
  ["j k", "move"],
  ["gg G", "first, last"],
  ["^d ^u", "half page"],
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
