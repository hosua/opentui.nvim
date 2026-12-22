import { describe, expect, test } from "bun:test";
import { initNav, type Nav, navKey } from "../src/lib/nav.ts";

const lines = ["alpha", "beta", "gamma", "beta two", "delta"];
const ctx = (total = 100, page = 20) => ({ total, page, matches: (q: string) => lines.flatMap((l, i) => (q && l.includes(q) ? [i] : [])) });

function press(keys: string[], from: Nav = initNav(), c = ctx()) {
  let nav = from;
  let action: string | null = null;
  for (const k of keys) {
    const r = navKey(nav, k, c);
    nav = r.nav;
    action = r.action ?? action;
  }
  return { nav, action };
}

describe("vim-like navigation", () => {
  test("j k move and stop at both ends", () => {
    expect(press(["j", "j", "k"]).nav.cursor).toBe(1);
    expect(press(["k"]).nav.cursor).toBe(0);
    expect(press(["G", "j"]).nav.cursor).toBe(99);
  });
  test("counts: 5j, 12G, 3gg", () => {
    expect(press(["5", "j"]).nav.cursor).toBe(5);
    expect(press(["1", "2", "G"]).nav.cursor).toBe(11);
    expect(press(["3", "g", "g"]).nav.cursor).toBe(2);
  });
  test("gg and G", () => {
    expect(press(["G", "g", "g"]).nav.cursor).toBe(0);
    expect(press(["G"]).nav.cursor).toBe(99);
    expect(press(["g", "x"]).nav.pending).toBe("");
  });
  test("Home and End act like gg and G, counts included", () => {
    expect(press(["home"]).nav.cursor).toBe(0);
    expect(press(["end"]).nav.cursor).toBe(99);
    expect(press(["end", "home"]).nav.cursor).toBe(0);
    expect(press(["1", "2", "home"]).nav.cursor).toBe(11);
    expect(press(["5", "end"]).nav.cursor).toBe(4);
    expect(press(["G", "home"]).nav.cursor).toBe(0);
  });
  test("half and full pages", () => {
    expect(press(["C-d"]).nav.cursor).toBe(10);
    expect(press(["C-d", "C-u"]).nav.cursor).toBe(0);
    expect(press(["C-f"]).nav.cursor).toBe(18);
    expect(press(["C-f", "C-b"]).nav.cursor).toBe(0);
  });
  test("PageDown and PageUp act exactly like C-d and C-u", () => {
    expect(press(["pagedown"]).nav).toEqual(press(["C-d"]).nav);
    expect(press(["pageup"]).nav).toEqual(press(["C-u"]).nav);
    expect(press(["pagedown"]).nav.cursor).toBe(10);
    expect(press(["pagedown", "pageup"]).nav.cursor).toBe(0);
    expect(press(["G", "pageup"]).nav.cursor).toBe(89);
    expect(press(["3", "pagedown"]).nav.cursor).toBe(10);
  });
  test("search jumps to the next match, n and N cycle, wrap around", () => {
    const s = press(["/", "b", "e", "t", "a", "return"]);
    expect(s.nav.cursor).toBe(1);
    expect(s.nav.query).toBe("beta");
    expect(press(["n"], s.nav).nav.cursor).toBe(3);
    expect(press(["n", "n"], s.nav).nav.cursor).toBe(1);
    expect(press(["N"], s.nav).nav.cursor).toBe(3);
  });
  test("search prompt edits, cancels and reports a miss", () => {
    expect(press(["/", "a", "b", "backspace"]).nav.input).toBe("a");
    expect(press(["/", "x", "escape"]).nav).toMatchObject({ searching: false, input: "" });
    const miss = press(["/", "z", "z", "return"]);
    expect(miss.nav.notFound).toBe(true);
    expect(miss.nav.cursor).toBe(0);
    expect(press(["/", "a", "space", "b"]).nav.input).toBe("a b");
  });
  test("q and Esc quit, Enter selects, Esc first clears a count", () => {
    expect(press(["q"]).action).toBe("quit");
    expect(press(["escape"]).action).toBe("quit");
    expect(press(["return"]).action).toBe("select");
    expect(press(["3", "escape"]).action).toBeNull();
  });
  test("an empty list never moves the cursor below zero", () => {
    expect(press(["j", "G", "home", "end", "pagedown", "pageup"], initNav(), ctx(0)).nav.cursor).toBe(0);
  });
});
