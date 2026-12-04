import { describe, expect, test } from "bun:test";
import { treeKind } from "../src/lib/ui/tree/kind.ts";
import { lines, stops, type TreeNode, type TreeSpec, type TreeState } from "../src/lib/ui/tree/model.ts";
import { events, frame, fx, press } from "./helpers/wave_b.ts";

const spec = fx<TreeSpec>("tree_demo.json");
const init = (s: TreeSpec = spec) => treeKind.init(s as never, { w: 60, h: 14 });
const ids = (s: TreeState) => stops(s).map((v) => v.node.id);

describe("tree reducer", () => {
  test("starts with the nodes the spec opened, cursor on the first", () => {
    const s = init();
    expect(ids(s)).toEqual(["src", "src/main.ts", "src/lib", "src/lib/rpc.ts", "src/lib/old.ts", "src/empty", "vendor", "README.md"]);
    expect(s.cursor).toBe("src");
  });

  test("h closes an open node, then moves to the parent; l opens, then steps into the first child", () => {
    let s = init();
    s = press(treeKind, s, ["h"]).state;
    expect(ids(s)).toEqual(["src", "vendor", "README.md"]);
    s = press(treeKind, s, ["l"]).state;
    expect(ids(s)).toContain("src/main.ts");
    s = press(treeKind, s, ["l"]).state;
    expect(s.cursor).toBe("src/main.ts");
    s = press(treeKind, s, ["h"]).state;
    expect(s.cursor).toBe("src");
  });

  test("za and Tab fold, zM closes all and zR opens what is loaded", () => {
    let s = init();
    s = press(treeKind, s, ["z", "a"]).state;
    expect(ids(s)).toEqual(["src", "vendor", "README.md"]);
    s = press(treeKind, s, ["tab"]).state;
    expect(ids(s)).toContain("src/lib");
    s = press(treeKind, s, ["z", "M"]).state;
    expect(ids(s)).toEqual(["src", "vendor", "README.md"]);
    s = press(treeKind, s, ["z", "R"]).state;
    expect(ids(s)).toContain("src/lib/rpc.ts");
    // zR never fetches a lazy node
    expect(events(press(treeKind, s, ["z", "R"]).effects)).toEqual([]);
  });

  test("closing a node with the cursor inside it puts the cursor on the node", () => {
    let s = press(treeKind, init(), ["j", "j", "j"]).state; // src/lib/rpc.ts
    expect(s.cursor).toBe("src/lib/rpc.ts");
    s = treeKind.reduce(s, { type: "key", key: "g" }).state;
    s = press(treeKind, init(), ["j", "j", "h"]).state; // on src/lib, close it
    expect(ids(s)).not.toContain("src/lib/rpc.ts");
    expect(s.cursor).toBe("src/lib");
  });

  test("enter folds a branch and selects a leaf", () => {
    const r = press(treeKind, init(), ["j", "return"]);
    expect(events(r.effects)).toEqual([{ action: "select", row: "src/main.ts", marked: [], query: "" }]);
    const fold = press(treeKind, init(), ["return"]);
    expect(events(fold.effects)).toEqual([]);
    expect(ids(fold.state)).toEqual(["src", "vendor", "README.md"]);
  });

  test("a lazy node asks for its children once, shows a busy row, and a children patch fills it", () => {
    let s = press(treeKind, init(), ["j", "j", "j", "j", "j", "j"]).state;
    expect(s.cursor).toBe("vendor");
    const r = press(treeKind, s, ["l"]);
    expect(events(r.effects)).toEqual([{ action: "expand", row: "vendor", marked: [], query: "" }]);
    s = r.state;
    expect(frame(treeKind, s, { w: 60, h: 14 }).join("\n")).toContain("Loading…");
    // a second l while loading asks nothing more
    expect(press(treeKind, s, ["l"]).effects).toEqual([]);
    const kids: TreeNode[] = [{ id: "vendor/a", label: "a.lua" }];
    s = treeKind.reduce(s, { type: "patch", ops: [{ path: "children", value: { parent: "vendor", rows: kids } }] }).state;
    expect(ids(s)).toContain("vendor/a");
    expect(frame(treeKind, s, { w: 60, h: 14 }).join("\n")).not.toContain("Loading…");
    // closing and opening again does not fetch again
    s = press(treeKind, s, ["h", "l"]).state;
    expect(ids(s)).toContain("vendor/a");
  });

  test("a failed load shows the error under the node and l tries again", () => {
    let s = press(treeKind, init(), ["j", "j", "j", "j", "j", "j", "l"]).state;
    s = treeKind.reduce(s, { type: "patch", ops: [{ path: "children", value: { parent: "vendor", error: "timed out" } }] }).state;
    expect(frame(treeKind, s, { w: 60, h: 14 }).join("\n")).toContain("✗ timed out");
    s = press(treeKind, s, ["h"]).state;
    const again = press(treeKind, s, ["l"]);
    expect(events(again.effects).map((e) => e.action)).toEqual(["expand"]);
  });

  test("an empty branch says so", () => {
    const s = press(treeKind, init(), ["j", "j", "j", "j", "j"]).state;
    expect(s.cursor).toBe("src/empty");
    expect(lines(s).some((l) => "note" in l && l.note === "empty")).toBe(false);
    const open = press(treeKind, s, ["l"]).state;
    expect(frame(treeKind, open, { w: 60, h: 14 }).join("\n")).toContain("Nothing here");
  });

  test("J and K jump between top-level nodes", () => {
    const s = press(treeKind, init(), ["J"]).state;
    expect(s.cursor).toBe("vendor");
    expect(press(treeKind, s, ["K"]).state.cursor).toBe("src");
  });

  test("marks and search", () => {
    const r = press(treeKind, init(), ["j", "space"]);
    expect(events(r.effects)[0]).toMatchObject({ action: "marks", marked: ["src/main.ts"] });
    const found = press(treeKind, init(), ["/", ..."rpc", "return"]).state;
    expect(found.cursor).toBe("src/lib/rpc.ts");
  });

  test("a rows patch keeps expanded nodes open and the cursor on its node", () => {
    let s = press(treeKind, init(), ["j", "j"]).state; // src/lib
    s = treeKind.reduce(s, { type: "patch", ops: [{ path: "rows", value: spec.rows }] }).state;
    expect(s.cursor).toBe("src/lib");
    expect(ids(s)).toContain("src/lib/rpc.ts");
  });
});

describe("tree view", () => {
  test("indent, chevrons, hints", () => {
    const f = frame(treeKind, init(), { w: 60, h: 14 });
    expect(f[0]).toContain("▾ src");
    expect(f[2]).toContain("▾ lib");
    expect(f[3]).toContain("rpc.ts");
    expect(f.join("\n")).toContain("▸ vendor");
    for (const l of f) expect(Bun.stringWidth(l)).toBe(60);
  });
});
