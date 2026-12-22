// The md legend (Lua, in the float's border) and nav.ts must list exactly the keys that
// work: a key handled but not listed, or listed but not handled, fails here.
import { describe, expect, test } from "bun:test";
import { readFileSync } from "node:fs";
import { join } from "node:path";
import { NAV } from "../src/lib/legend.ts";
import { initNav, navKey } from "../src/lib/nav.ts";

const root = join(import.meta.dir, "../..");
const ctx = { total: 100, page: 20, matches: () => [] as number[] };

/** The Lua legend entries, read from term.lua. */
function luaLegend(): [string, string][] {
  const src = readFileSync(join(root, "lua/opentui/term.lua"), "utf8");
  const body = /M\.LEGENDS = \{\s*md = \{([\s\S]*?)\n {2}\},/.exec(src)?.[1] ?? "";
  return [...body.matchAll(/\{ "([^"]+)", "([^"]+)" \}/g)].map((m) => [m[1] as string, m[2] as string]);
}

/** What each legend key stands for, as the key names keys.ts produces. */
const KEYS: Record<string, string[]> = {
  "j/k": ["j", "k"],
  "gg/G/Home/End": ["g", "G", "home", "end"],
  "^d/^u/PgUp/PgDn": ["C-d", "C-u", "pageup", "pagedown"],
  "^f/^b": ["C-f", "C-b"],
  "1-9": ["1", "2", "3", "4", "5", "6", "7", "8", "9"],
  "/": ["/"],
  "n/N": ["n", "N"],
  "q/Esc": ["q", "escape"],
};

/** Every key name that changes something when pressed in a fresh state with a query set. */
function working(): Set<string> {
  const names = [
    ...[..."abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789/?:;.,"],
    ...["up", "down", "left", "right", "pageup", "pagedown", "home", "end", "return", "escape", "space", "tab", "backspace"],
    ...[..."abcdefghijklmnopqrstuvwxyz"].map((c) => `C-${c}`),
  ];
  const out = new Set<string>();
  const base = { ...initNav(5), query: "x" };
  const c = { ...ctx, matches: (q: string) => (q ? [1, 9] : []) };
  for (const k of names) {
    if (k === "0") continue; // only continues a count, never starts one
    if (k === "return") continue; // nav reports "select", which md view ignores
    const r = navKey(base, k, c);
    // "g" alone only arms gg; count digits only arm a count: both change state without acting.
    if (r.action || JSON.stringify(r.nav) !== JSON.stringify(base)) out.add(k);
  }
  return out;
}

describe("md legend", () => {
  test("lists exactly the keys nav.ts handles", () => {
    const listed = new Set(luaLegend().flatMap(([k]) => KEYS[k] ?? [`UNKNOWN(${k})`]));
    expect([...listed].filter((k) => k.startsWith("UNKNOWN"))).toEqual([]);
    expect([...working()].sort()).toEqual([...listed].sort());
  });

  test("the in-window legend (NAV) names the same keys", () => {
    const text = NAV.map(([k]) => k).join(" ");
    for (const k of ["j k", "gg G", "Home End", "^d ^u", "PgUp PgDn", "^f ^b", "1-9", "/ n N", "q esc"]) expect(text).toContain(k);
  });

  test("the border legend fits a 100 column window", () => {
    const w = luaLegend().reduce((n, [k, d]) => n + k.length + 1 + d.length + 2, 0);
    expect(w).toBeLessThanOrEqual(100);
  });
});
