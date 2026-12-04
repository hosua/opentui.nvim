// `h:select(id)`: a `cursor` patch moves the cursor to a row, opening whatever hides it.
import { describe, expect, test } from "bun:test";
import { listKind } from "../src/lib/ui/section_list/kind.ts";
import type { ListSpec, ListState } from "../src/lib/ui/section_list/model.ts";
import { tableKind } from "../src/lib/ui/table/kind.ts";
import type { TableSpec, TableState } from "../src/lib/ui/table/model.ts";
import { treeKind } from "../src/lib/ui/tree/kind.ts";
import { stops, type TreeSpec, type TreeState } from "../src/lib/ui/tree/model.ts";
import { fx } from "./helpers/wave_b.ts";

const size = { w: 80, h: 24 };
const cursor = (id: string) => [{ path: "cursor", value: id }];

describe("cursor patch", () => {
  test("list: lands on the row and opens its collapsed section", () => {
    const st = listKind.init(fx<ListSpec>("list_demo.json") as never, size);
    const r = listKind.reduce(st, { type: "patch", ops: cursor("a2") }).state as ListState;
    expect(r.cursor).toEqual({ section: "old", row: "a2" });
    expect(r.collapsed.old).toBeUndefined();
  });
  test("table: lands on the row; an unknown id changes nothing", () => {
    const st = tableKind.init(fx<TableSpec>("table_demo.json") as never, size);
    expect((tableKind.reduce(st, { type: "patch", ops: cursor("p60114") }).state as TableState).cursor).toBe("p60114");
    expect((tableKind.reduce(st, { type: "patch", ops: cursor("nope") }).state as TableState).cursor).toBe(st.cursor);
  });
  test("tree: opens the branches above the node", () => {
    const st = treeKind.init(fx<TreeSpec>("tree_demo.json") as never, size);
    const closed = treeKind.reduce(treeKind.reduce(st, { type: "key", key: "z" }).state, { type: "key", key: "M" }).state as TreeState;
    expect(stops(closed).map((v) => v.node.id)).not.toContain("src/lib/rpc.ts");
    const r = treeKind.reduce(closed, { type: "patch", ops: cursor("src/lib/rpc.ts") }).state as TreeState;
    expect(r.cursor).toBe("src/lib/rpc.ts");
    expect(stops(r).map((v) => v.node.id)).toContain("src/lib/rpc.ts");
  });
});
