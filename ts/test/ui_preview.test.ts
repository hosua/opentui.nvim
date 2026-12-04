import { describe, expect, test } from "bun:test";
import { rowText } from "../src/lib/rows.ts";
import { contrast } from "../src/lib/theme.ts";
import { windowKind } from "../src/lib/ui/kinds.ts";
import { highlight, supported } from "../src/lib/ui/preview/highlight.ts";
import { fits, initPv, layout, type PreviewContent } from "../src/lib/ui/preview/model.ts";
import { diffRow } from "../src/lib/ui/preview/view.ts";
import type { ListSpec } from "../src/lib/ui/section_list/model.ts";
import type { TableSpec } from "../src/lib/ui/table/model.ts";
import { events, frame, fx, press, theme } from "./helpers/wave_b.ts";

const list = fx<ListSpec>("list_preview.json");
const kind = windowKind(list as never);
const BIG = { w: 100, h: 24 };
const init = (s: ListSpec = list, size = BIG) => kind.init(s as never, size);
type W = { s: { pv: { visible: boolean; row?: string; pending?: string; content?: PreviewContent; scroll: number } } };
const pv = (w: unknown) => (w as W).s.pv;
const fire = (w: unknown) => kind.reduce(w as never, { type: "fire", token: pv(w).pending ?? "" });
const answer = (w: unknown, c: PreviewContent) => kind.reduce(w as never, { type: "patch", ops: [{ path: "preview", value: c }] }).state;
const text = (w: unknown, size = BIG) => frame(kind, w, size);

describe("layout", () => {
  const spec = { position: "right" as const };
  test("a right pane takes about 45% and the divider; the body gets the rest", () => {
    const l = layout(initPv(spec), { w: 100, h: 20 });
    expect(l.pane?.size).toEqual({ w: 45, h: 20 });
    expect(l.inner).toEqual({ w: 54, h: 20 });
  });
  test("a bottom pane takes 40% of the height and a divider row", () => {
    const l = layout(initPv({ position: "bottom" }), { w: 80, h: 30 });
    expect(l.pane?.size).toEqual({ w: 80, h: 12 });
    expect(l.inner).toEqual({ w: 80, h: 17 });
  });
  test("narrow terminals drop the pane", () => {
    expect(fits(spec, { w: 56, h: 20 })).toBe(false);
    expect(layout(initPv(spec), { w: 56, h: 20 })).toEqual({ inner: { w: 56, h: 20 } });
    expect(layout(initPv({ position: "bottom" }), { w: 80, h: 11 }).pane).toBeUndefined();
  });
  test("p does nothing where the pane does not fit, and the pane is still there when the window grows", () => {
    const narrow = kind.reduce(init() as never, { type: "size", size: { w: 50, h: 24 } }).state;
    const after = press(kind, narrow, ["p"]).state;
    expect(pv(after).visible).toBe(true);
    expect(JSON.stringify(after)).toBe(JSON.stringify(narrow));
    const wide = kind.reduce(after as never, { type: "size", size: BIG }).state;
    expect(frame(kind, wide, BIG)[0]).toContain("│");
  });

  test("hidden with p: the body gets everything", () => {
    expect(layout({ ...initPv(spec), visible: false }, { w: 100, h: 20 }).pane).toBeUndefined();
  });
});

describe("preview composite on a list", () => {
  test("a row under the cursor is wanted at once; firing asks Lua for it once", () => {
    const w = press(kind, init(), ["j", "j"]).state;
    expect(pv(w).pending).toBe(pv(w).row);
    const r = fire(w);
    expect(events(r.effects)).toEqual([{ action: "preview", row: pv(w).row, marked: [], query: "" }]);
    expect(pv(r.state).pending).toBeUndefined();
    expect(pv(r.state).content?.kind).toBe("loading");
    // a stale token fires nothing
    expect(kind.reduce(r.state as never, { type: "fire", token: "x" }).effects).toEqual([]);
  });

  test("moving the cursor re-arms the token for the new row only; headers have no preview", () => {
    let w = press(kind, init(), ["j", "j"]).state;
    expect(pv(w).row).toBe("wt");
    expect(pv(w).pending).toBe("wt");
    w = fire(w).state;
    w = press(kind, w, ["j"]).state;
    expect(pv(w).row).toBe("trunk");
    expect(pv(w).pending).toBe("trunk");
    w = press(kind, w, ["K"]).state;
    expect(pv(w).row).toBeUndefined();
    expect(pv(w).pending).toBeUndefined();
  });

  test("an answer shows when its row is still under the cursor, and is dropped when the cursor left", () => {
    let w = fire(press(kind, init(), ["j", "j"]).state).state; // asked for wt
    w = press(kind, w, ["j"]).state; // the cursor moved to trunk
    const stale = answer(w, { row: "wt", kind: "lines", lines: ["stale-text"] });
    expect(text(stale).join("\n")).not.toContain("stale-text");
    w = answer(w, { row: "trunk", kind: "lines", lines: ["line one", "line two"] });
    expect(text(w).join("\n")).toContain("line two");
  });

  test("p hides and shows the pane, asking again only when the row has no content", () => {
    let w = answer(fire(press(kind, init(), ["j", "j"]).state).state, { row: "wt", kind: "lines", lines: ["hello"] });
    w = press(kind, w, ["p"]).state;
    expect(pv(w).visible).toBe(false);
    expect(text(w).join("\n")).not.toContain("hello");
    const back = press(kind, w, ["p"]).state;
    expect(pv(back).pending).toBeUndefined();
    expect(text(back).join("\n")).toContain("hello");
    // moving while hidden does not arm anything
    const moved = press(kind, w, ["j"]).state;
    expect(pv(moved).pending).toBeUndefined();
    expect(pv(press(kind, moved, ["p"]).state).pending).toBe(pv(moved).row);
  });

  test("C-f and C-b scroll the pane and stay inside the text", () => {
    const lines = Array.from({ length: 60 }, (_, i) => `row ${i}`);
    let w = answer(fire(press(kind, init(), ["j", "j"]).state).state, { row: "wt", kind: "lines", lines });
    w = press(kind, w, ["C-f"]).state;
    expect(pv(w).scroll).toBeGreaterThan(0);
    w = press(kind, w, ["C-f", "C-f", "C-f", "C-f", "C-f", "C-f"]).state;
    expect(pv(w).scroll).toBeLessThanOrEqual(60);
    w = press(kind, w, ["C-b", "C-b", "C-b", "C-b", "C-b", "C-b", "C-b", "C-b"]).state;
    expect(pv(w).scroll).toBe(0);
  });

  test("the legend adds `p preview` (and scroll while shown) before `q close`, and only where the pane fits", () => {
    const keys = (w: unknown) => kind.legend(w as never).map((i) => i.key);
    expect(keys(init()).slice(-3)).toEqual(["p", "<C-f>/<C-b>", "q"]);
    expect(keys(press(kind, init(), ["p"]).state).slice(-2)).toEqual(["p", "q"]);
    const small = kind.reduce(init() as never, { type: "size", size: { w: 50, h: 20 } }).state;
    expect(keys(small)).not.toContain("p");
  });

  test("the window text has the list on the left, the divider and the pane on the right", () => {
    const w = answer(fire(press(kind, init(), ["j", "j"]).state).state, {
      row: "wt",
      kind: "lines",
      lines: ["alpha"],
      title: "working tree",
    });
    const f = text(w);
    expect(f[0]).toContain("│");
    expect(f.join("\n")).toContain("working tree");
    for (const l of f) expect(Bun.stringWidth(l)).toBe(BIG.w);
  });

  test("a bottom pane puts a rule with the title between the body and the pane", () => {
    const b = { ...list, preview: { position: "bottom" as const, has_on_preview: true } };
    const k = windowKind(b as never);
    const w = k.init(b as never, { w: 80, h: 30 });
    const f = frame(k, w, { w: 80, h: 30 });
    expect(f.some((l) => l.startsWith("──"))).toBe(true);
    expect(f.length).toBe(30);
  });

  test("error, empty and loading states are words in the pane", () => {
    const base = fire(press(kind, init(), ["j", "j"]).state).state;
    expect(text(base).join("\n")).toContain("Loading…");
    expect(text(answer(base, { row: "wt", kind: "error", message: "timed out" })).join("\n")).toContain("timed out");
    expect(text(answer(base, { row: "wt", kind: "empty", message: "No changes" })).join("\n")).toContain("No changes");
  });

  test("the same composite wraps a table", () => {
    const t = { ...fx<TableSpec>("table_demo.json"), preview: { position: "right" as const, has_on_preview: true } };
    const k = windowKind(t as never);
    const w = k.init(t as never, BIG);
    expect(((w as W).s.pv as { row?: string }).row).toBe("p70001");
    expect(k.legend(w as never).map((i) => i.key)).toContain("p");
  });
});

describe("diff and code colouring", () => {
  test("added, removed, hunk and header lines use the add, remove, hunk and section tokens", () => {
    const k = theme.tokens;
    expect(diffRow("+new", theme)[0]?.fg).toBe(k.add);
    expect(diffRow("-old", theme)[0]?.fg).toBe(k.remove);
    expect(diffRow("@@ -1,2 +1,3 @@", theme)[0]?.fg).toBe(k.hunk);
    expect(k.hunk).not.toBe(k.add);
    expect(diffRow("+++ b/file", theme)[0]?.fg).toBe(k.section);
    expect(diffRow(" context", theme)[0]?.fg).toBe(k.fg);
  });

  test("the pinned theme reads at 4.5:1 for every diff colour", () => {
    for (const t of ["add", "remove", "hunk", "change", "section", "fg"] as const)
      expect(contrast(theme.tokens[t], theme.tokens.bg)).toBeGreaterThanOrEqual(4.5);
  });

  test("lua: comments, strings, numbers and keywords; a block comment spans lines", () => {
    const rows = highlight(["local x = 1 -- note", 'local s = "a"', "--[[ open", "still ]] x"], "lua", theme.tokens);
    const by = (i: number, t: string) => rows?.[i]?.find((s) => s.t.includes(t));
    expect(by(0, "local")?.fg).toBe(theme.tokens.mode);
    expect(by(0, "1")?.fg).toBe(theme.tokens.warn);
    expect(by(0, "-- note")?.fg).toBe(theme.tokens.desc);
    expect(by(1, '"a"')?.fg).toBe(theme.tokens.ok);
    expect(by(3, "still")?.fg).toBe(theme.tokens.desc);
    expect(rows?.map((r) => rowText(r))).toEqual(["local x = 1 -- note", 'local s = "a"', "--[[ open", "still ]] x"]);
  });

  test("an unknown language is drawn plain", () => {
    expect(highlight(["x"], "brainfuck", theme.tokens)).toBeNull();
    expect(supported("typescript")).toBe(true);
    expect(supported(undefined)).toBe(false);
  });
});

describe("busy line", () => {
  test("h:busy shows one line above the bottom edge and shrinks the body by one; idle clears it", () => {
    const k = windowKind(list);
    let w = k.init(list as never, { w: 60, h: 16 });
    w = k.reduce(w as never, { type: "patch", ops: [{ path: "busy", value: "Fetching origin…" }] }).state;
    const f = frame(k, w, { w: 60, h: 16 });
    expect(f.length).toBe(16);
    expect(f[15]).toContain("Fetching origin…");
    w = k.reduce(w as never, { type: "patch", ops: [{ path: "busy", value: null }] }).state;
    expect(frame(k, w, { w: 60, h: 16 }).join("\n")).not.toContain("Fetching");
  });
});
