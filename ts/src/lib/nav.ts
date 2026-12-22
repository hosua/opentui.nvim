// Vim-like list navigation as a pure state machine, identical in every plugin:
// j k gg G (with counts), Home End (first/last, like gg/G), C-d C-u C-f C-b,
// PageDown PageUp (same as C-d C-u), / n N search, Enter selects, q and Esc quit.
// Arrows are j/k aliases in a flat list; nothing else is handled: the legends list exactly
// these keys, and test/legend_sync.test.ts keeps the two in step.
// Key names are the ones keys.ts produces.
export interface Nav {
  cursor: number;
  /** Digits typed so far ("12" in 12j). */
  count: string;
  /** "g" while waiting for the second key of gg. */
  pending: string;
  /** True while the / prompt is open. */
  searching: boolean;
  input: string;
  /** The committed search; n and N repeat it. */
  query: string;
  /** Set when the last search found nothing. */
  notFound: boolean;
}

export interface NavCtx {
  total: number;
  /** Rows of the viewport; half and full pages derive from it. */
  page: number;
  /** Row indices matching a query, ascending. */
  matches: (query: string) => number[];
}

export type NavAction = "quit" | "select" | null;

export const initNav = (cursor = 0): Nav => ({ cursor, count: "", pending: "", searching: false, input: "", query: "", notFound: false });

const clampTo = (n: number, total: number) => Math.max(0, Math.min(n, Math.max(0, total - 1)));

function jump(nav: Nav, ctx: NavCtx, dir: 1 | -1, from: number): Nav {
  const hits = ctx.matches(nav.query);
  if (hits.length === 0) return { ...nav, notFound: true };
  const next = dir === 1 ? (hits.find((i) => i > from) ?? hits[0]) : ([...hits].reverse().find((i) => i < from) ?? hits[hits.length - 1]);
  return { ...nav, cursor: next as number, notFound: false };
}

export function navKey(nav: Nav, key: string, ctx: NavCtx): { nav: Nav; action: NavAction } {
  const done = (n: Nav, action: NavAction = null) => ({ nav: n, action });
  if (nav.searching) {
    if (key === "escape") return done({ ...nav, searching: false, input: "" });
    if (key === "return") {
      const q = nav.input;
      const base = { ...nav, searching: false, input: "", query: q };
      // A fresh search starts at the cursor itself, so a match under it counts.
      return done(q === "" ? base : jump(base, ctx, 1, nav.cursor - 1));
    }
    if (key === "backspace") return done({ ...nav, input: [...nav.input].slice(0, -1).join("") });
    if (key === "space") return done({ ...nav, input: `${nav.input} ` });
    if ([...key].length === 1) return done({ ...nav, input: nav.input + key });
    return done(nav);
  }
  // An Alt chord no list binds is not a motion: it leaves a pending count (or `g`) alone (rule 07).
  if (key.startsWith("A-")) return done(nav);
  const n = nav.count === "" ? 1 : Number(nav.count);
  const reset = { ...nav, count: "", pending: "" };
  const go = (cursor: number) => done({ ...reset, cursor: clampTo(cursor, ctx.total) });
  if (nav.pending === "g") {
    return key === "g" ? go(nav.count === "" ? 0 : n - 1) : done(reset);
  }
  if (/^[1-9]$/.test(key) || (key === "0" && nav.count !== "")) return done({ ...nav, count: nav.count + key });
  const half = Math.max(1, Math.floor(ctx.page / 2));
  switch (key) {
    case "j":
      return go(nav.cursor + n);
    case "k":
      return go(nav.cursor - n);
    case "g":
      return done({ ...nav, pending: "g" });
    case "G":
    case "end":
      return go(nav.count === "" ? ctx.total - 1 : n - 1);
    case "home":
      return go(nav.count === "" ? 0 : n - 1);
    case "C-d":
    case "pagedown":
      return go(nav.cursor + half);
    case "C-u":
    case "pageup":
      return go(nav.cursor - half);
    case "C-f":
      return go(nav.cursor + Math.max(1, ctx.page - 2));
    case "C-b":
      return go(nav.cursor - Math.max(1, ctx.page - 2));
    case "/":
      return done({ ...reset, searching: true, input: "", notFound: false });
    case "n":
      return nav.query === "" ? done(reset) : done(jump(reset, ctx, 1, nav.cursor));
    case "N":
      return nav.query === "" ? done(reset) : done(jump(reset, ctx, -1, nav.cursor));
    case "return":
      return done(reset, "select");
    case "q":
      return done(reset, "quit");
    case "escape":
      return nav.count !== "" ? done(reset) : done(reset, "quit");
    default:
      return done(reset);
  }
}
