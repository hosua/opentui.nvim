// Wave D, list: search jumps in multi lists and into folded sections.
import { describe, expect, test } from "bun:test";
import { type Effect, initState, type ListSpec, type ListState, reduce } from "../src/lib/ui/section_list/model.ts";
import { initState as tabsInit, reduce as tabsReduce } from "../src/lib/ui/tabs/model.ts";

function press(keys: string[], from: ListState) {
  let state = from;
  const effects: Effect[] = [];
  for (const key of keys) {
    const r = reduce(state, { type: "key", key });
    state = r.state;
    effects.push(...r.effects);
  }
  return { state, effects };
}
const type = (q: string) => ["/", ...[...q], "return"];

const multi: ListSpec = {
  kind: "list",
  id: "cleanup",
  multi: true,
  search: true,
  sections: [
    {
      id: "here",
      title: "This project",
      rows: [
        { id: "a", label: "alpha" },
        { id: "b", label: "beta" },
      ],
    },
    {
      id: "other",
      title: "Other projects",
      collapsed: true,
      rows: [
        { id: "g", label: "gamma" },
        { id: "d", label: "delta" },
      ],
    },
  ],
};

describe("/ in a multi list", () => {
  test("jumps to the match, n and N repeat it, and marks survive", () => {
    let st = initState(multi, 20);
    st = press(["j", "space"], st).state; // mark alpha
    expect(st.marked).toEqual(["a"]);
    st = press(type("beta"), st).state;
    expect(st.cursor).toEqual({ section: "here", row: "b" });
    expect(st.marked).toEqual(["a"]);
    const again = press(["n"], st).state;
    expect(again.cursor).toEqual({ section: "here", row: "b" }); // the only match
  });

  test("a match inside a folded section opens it and lands on the row", () => {
    const st = press(type("gam"), initState(multi, 20)).state;
    expect(st.collapsed.other).toBeUndefined();
    expect(st.cursor).toEqual({ section: "other", row: "g" });
    expect(st.nav.notFound).toBe(false);
  });

  test("n walks across matches in every section, folded ones included", () => {
    let st = press(type("a"), initState(multi, 20)).state; // alpha, beta, gamma, delta all have an a
    const seen: string[] = [st.cursor.row ?? st.cursor.section];
    for (let i = 0; i < 4; i++) {
      st = press(["n"], st).state;
      seen.push(st.cursor.row ?? st.cursor.section);
    }
    expect(seen.slice(0, 5)).toEqual(["a", "b", "g", "d", "a"]);
    expect(st.collapsed.other).toBeUndefined();
  });

  test("no match: the cursor and the folds stay, and the status says so", () => {
    const st0 = initState(multi, 20);
    const st = press(type("zzz"), st0).state;
    expect(st.cursor).toEqual(st0.cursor);
    expect(st.collapsed).toEqual(st0.collapsed);
    expect(st.nav.notFound).toBe(true);
  });

  test("j/k still walk only what is on screen", () => {
    const st = press(["G"], initState(multi, 20)).state;
    expect(st.cursor).toEqual({ section: "other" }); // the folded section's header is the last stop
  });

  test("inside tabs the same search reaches the same row", () => {
    let t = tabsInit({ kind: "tabs", id: "t", tabs: [{ id: "c", title: "Cleanup", spec: multi }] } as never, { w: 60, h: 20 });
    for (const key of type("delta")) t = tabsReduce(t, { type: "key", key }).state;
    const kid = t.kids.c as ListState;
    expect(kid.cursor).toEqual({ section: "other", row: "d" });
    expect(kid.collapsed.other).toBeUndefined();
  });
});
