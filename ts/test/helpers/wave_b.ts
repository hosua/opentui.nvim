// Shared by the wave B tests (table, tree, tabs, preview): fixtures, a pinned theme and a way to
// press keys on a Kind without a terminal.
import { readFileSync } from "node:fs";
import { join } from "node:path";
import { rowText } from "../../src/lib/rows.ts";
import { loadThemeFile } from "../../src/lib/theme.ts";
import type { AnyKind } from "../../src/lib/ui/kind.ts";
import type { Effect } from "../../src/lib/ui/section_list/model.ts";

export const FIX = join(import.meta.dir, "..", "fixtures");
export const fx = <T>(name: string): T => JSON.parse(readFileSync(join(FIX, name), "utf8")) as T;
export const theme = loadThemeFile(join(FIX, "theme_pinned.json"));

export interface Run<S> {
  state: S;
  effects: Effect[];
}

/** Press keys on a kind; returns the state and every effect produced. */
export function press<S>(kind: AnyKind, state: S, keys: string[]): Run<S> {
  const effects: Effect[] = [];
  let s = state;
  for (const key of keys) {
    const r = kind.reduce(s as never, { type: "key", key });
    s = r.state as S;
    effects.push(...r.effects);
  }
  return { state: s, effects };
}

export const events = (fx: Effect[]) => fx.flatMap((e) => (e.type === "event" ? [e.event] : []));

/** The frame of a kind as text lines. */
export function frame(kind: AnyKind, state: unknown, size: { w: number; h: number }): string[] {
  return kind.render(state as never, size, theme).rows.map(rowText);
}
