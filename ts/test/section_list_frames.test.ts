// Frame snapshots of the list window through OpenTUI's test renderer (the deterministic driver
// the binary also exposes as `host --script`), with a pinned theme file. A snapshot change needs
// a line in the PR saying why the frame changed.
import { afterAll, describe, expect, test } from "bun:test";
import { mkdtempSync, readFileSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { runScript, type Step } from "../src/host/driver.tsx";
import { loadThemeFile } from "../src/lib/theme.ts";
import type { ListSpec } from "../src/lib/ui/section_list/model.ts";

const FIX = join(import.meta.dir, "fixtures");
const spec = JSON.parse(readFileSync(join(FIX, "list_demo.json"), "utf8")) as ListSpec;
const theme = loadThemeFile(join(FIX, "theme_pinned.json"));
const dirs: string[] = [];
afterAll(() => {
  for (const d of dirs) rmSync(d, { recursive: true, force: true });
});

async function frame(s: ListSpec, size: [number, number], steps: Step[] = []): Promise<string> {
  const dir = mkdtempSync(join(tmpdir(), "otn-frame-"));
  dirs.push(dir);
  await runScript({ spec: s, script: [...steps, { frame: "f" }], framesDir: dir, theme, size: { w: size[0], h: size[1] } });
  return readFileSync(join(dir, "f.txt"), "utf8");
}

describe("list frames", () => {
  test("normal", async () => {
    expect(await frame(spec, [80, 28])).toMatchSnapshot();
  });

  test("a section folded by the user (and the cursor on its header)", async () => {
    expect(await frame(spec, [80, 28], [{ keys: ["j", "return"] }])).toMatchSnapshot();
  });

  test("the empty section and a loading section", async () => {
    const loading: ListSpec = { ...spec, sections: spec.sections.map((s) => (s.id === "keys" ? { ...s, rows: "loading" as const } : s)) };
    const f = await frame(loading, [80, 28]);
    expect(f).toContain("No items");
    expect(f).toContain("Loading…");
    expect(f).toMatchSnapshot();
  });

  test("narrow: one column, hints clipped with an ellipsis, never the label", async () => {
    const f = await frame(spec, [40, 28]);
    expect(f).toMatchSnapshot();
    for (const l of f.split("\n")) expect(Bun.stringWidth(l)).toBeLessThanOrEqual(40);
    expect(f).toContain("working tree");
  });

  test("wide: two columns, balanced, left wins ties", async () => {
    const f = await frame(spec, [150, 24]);
    expect(f).toMatchSnapshot();
    const header = f.split("\n").find((l) => l.includes("▾ Targets")) ?? "";
    expect(header).toContain("▾ Meaning colours");
  });

  test("two columns also when forced with columns: 2, one column when forced to 1", async () => {
    const two = await frame({ ...spec, columns: 2 }, [90, 28]);
    expect((two.split("\n").find((l) => l.includes("▾ Targets")) ?? "").match(/▾/g)?.length).toBe(2);
    const one = await frame({ ...spec, columns: 1 }, [150, 28]);
    expect((one.split("\n").find((l) => l.includes("▾ Targets")) ?? "").match(/▾/g)?.length).toBe(1);
  });

  test("too small: a line asking for room instead of a broken layout", async () => {
    const f = await frame(spec, [20, 4]);
    expect(f.replace(/\s+/g, " ")).toContain("terminal too small: 20x4, need 28x6");
    expect(f).toMatchSnapshot();
  });

  test("marks show a green dot and the legend is the key table's", async () => {
    const f = await frame(spec, [100, 28], [{ keys: ["j", "j", "space", "j", "space"] }]);
    expect(f.match(/●/g)?.length).toBe(2);
    expect(f).toContain("␣ mark");
    expect(f).toMatchSnapshot();
  });

  test("search active: the prompt row and its legend", async () => {
    const f = await frame(spec, [100, 28], [{ keys: ["/", "d", "i"] }]);
    expect(f).toContain("/di▏");
    expect(f).toMatchSnapshot();
  });

  test("search committed: the status row names the query and n/N", async () => {
    const f = await frame(spec, [100, 28], [{ keys: ["/", "d", "i", "f", "f", "return"] }]);
    expect(f).toContain("/diff");
    expect(f).toContain("n/N next");
    expect(f).toContain("clear search");
  });

  test("the cursor scrolls the window", async () => {
    const f = await frame(spec, [80, 10], [{ key: "G" }]);
    expect(f).toContain("Stashes");
    expect(f).not.toContain("How to read");
  });

  test("a keyboard-only legend narrower than the window drops entries but keeps q close", async () => {
    const f = await frame(spec, [50, 20]);
    expect(f.trimEnd().split("\n").at(-1)).toContain("q close");
  });

  test("effects: select, a plugin key and quit are what the driver records", async () => {
    const dir = mkdtempSync(join(tmpdir(), "otn-fx-"));
    dirs.push(dir);
    const r = await runScript({ spec, script: [{ keys: ["j", "j", "return", "t", "q"] }], framesDir: dir, theme, size: { w: 80, h: 28 } });
    expect(r.effects.map((e) => (e.type === "event" ? e.event.action : e.type))).toEqual(["select", "tag", "quit"]);
    expect(JSON.parse(readFileSync(join(dir, "effects.json"), "utf8")).exited).toBe("quit");
  });
});
