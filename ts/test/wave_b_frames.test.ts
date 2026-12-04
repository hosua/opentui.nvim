// Frame snapshots of the wave B windows through OpenTUI's test renderer (the deterministic driver
// the binary also exposes as `host --script`), with a pinned theme file. A snapshot change needs a
// line in the PR saying why the frame changed.
import { afterAll, describe, expect, test } from "bun:test";
import { mkdtempSync, readFileSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { runScript, type Step } from "../src/host/driver.tsx";
import type { AnySpec } from "../src/host/Host.tsx";
import { fx, theme } from "./helpers/wave_b.ts";

const dirs: string[] = [];
afterAll(() => {
  for (const d of dirs) rmSync(d, { recursive: true, force: true });
});

async function run(spec: unknown, size: [number, number], steps: Step[] = []) {
  const dir = mkdtempSync(join(tmpdir(), "otn-frame-"));
  dirs.push(dir);
  const r = await runScript({
    spec: spec as AnySpec,
    script: [...steps, { frame: "f" }],
    framesDir: dir,
    theme,
    size: { w: size[0], h: size[1] },
  });
  return { text: readFileSync(join(dir, "f.txt"), "utf8"), effects: r.effects };
}
const lines = (t: string) => t.split("\n");

describe("table frames", () => {
  const spec = fx<AnySpec>("table_demo.json");
  test("normal: sorted by memory, descending", async () => {
    expect((await run(spec, [76, 14])).text).toMatchSnapshot();
  });
  test("s cycles the sort and the header shows it", async () => {
    const r = await run(spec, [76, 14], [{ keys: ["s", "s", "s", "s", "s", "s"] }]);
    // 6 presses from the memory-descending start: uptime asc, uptime desc, none, pid asc, pid desc, session asc
    expect(r.text).toContain("session ▴");
    expect(r.text).toMatchSnapshot();
  });
  test("narrow", async () => {
    const r = await run(spec, [36, 12]);
    expect(r.text).toMatchSnapshot();
    for (const l of lines(r.text)) expect(Bun.stringWidth(l)).toBeLessThanOrEqual(36);
  });
});

describe("tree frames", () => {
  const spec = fx<AnySpec>("tree_demo.json");
  test("normal", async () => {
    expect((await run(spec, [60, 14])).text).toMatchSnapshot();
  });
  test("a lazy node opened: the busy row, and the request reaches Lua", async () => {
    const r = await run(spec, [60, 14], [{ keys: ["j", "j", "j", "j", "j", "j", "l"] }]);
    expect(r.text).toContain("Loading…");
    expect(r.effects).toContainEqual({ type: "event", event: { action: "expand", row: "vendor", marked: [], query: "" } });
    expect(r.text).toMatchSnapshot();
  });
});

describe("tabs frames", () => {
  const spec = fx<AnySpec>("tabs_demo.json");
  test("the first tab", async () => {
    expect((await run(spec, [80, 20])).text).toMatchSnapshot();
  });
  test("the processes tab", async () => {
    expect((await run(spec, [80, 20], [{ key: "2" }])).text).toMatchSnapshot();
  });
  test("the cleanup tab: a tree with a pane below", async () => {
    const r = await run(spec, [80, 28], [{ key: "3" }]);
    expect(r.text).toMatchSnapshot();
  });
  test("a tab switch is an event with the tab id", async () => {
    const r = await run(spec, [80, 20], [{ key: "]" }]);
    expect(r.effects).toContainEqual({ type: "event", event: { action: "tab", tab: "processes", marked: [], query: "" } });
  });
});

describe("preview frames", () => {
  const spec = fx<AnySpec>("list_preview.json");
  test("the cursor on a row asks for its preview after the debounce, once", async () => {
    const r = await run(spec, [100, 24], [{ keys: ["j", "j"] }, { wait: "idle" }]);
    const asked = r.effects.filter((e) => e.type === "event" && e.event.action === "preview");
    expect(asked).toEqual([{ type: "event", event: { action: "preview", row: "wt", marked: [], query: "" } }]);
    expect(r.text).toContain("Loading…");
    expect(r.text).toMatchSnapshot();
  });
  test("a narrow terminal draws the list alone", async () => {
    const r = await run(spec, [50, 24], [{ keys: ["j", "j"] }, { wait: "idle" }]);
    // the window's own border is the only vertical rule: no divider, no pane
    for (const l of lines(r.text)) expect(l.split("│").length).toBeLessThanOrEqual(3);
    expect(r.text).not.toContain("Loading…");
    expect(r.effects.filter((e) => e.type === "event" && e.event.action === "preview")).toEqual([]);
  });
});

describe("search reaches every window through the host", () => {
  const type = (word: string): Step[] => [{ key: "/" }, { keys: [...word] }, { key: "return" }];
  test("a table finds a row by any cell", async () => {
    const r = await run(fx<AnySpec>("table_demo.json"), [76, 14], type("poke"));
    expect(r.text).toContain("/poke");
    expect(r.text).toMatchSnapshot();
  });
  test("a tree finds a nested node", async () => {
    const r = await run(fx<AnySpec>("tree_demo.json"), [60, 14], type("rpc"));
    expect(r.text).toContain("/rpc");
  });
  test("a tab searches without 1-9 or the brackets changing the tab", async () => {
    const r = await run(fx<AnySpec>("tabs_demo.json"), [80, 20], [{ key: "/" }, { keys: ["d", "e", "2", "]"] }]);
    expect(r.text).toContain("/de2]");
    expect(r.text).toContain("1 Sessions");
    expect(r.effects.filter((e) => e.type === "event" && e.event.action === "tab")).toEqual([]);
  });
  test("a list's search option reaches the host: / opens the prompt", async () => {
    const r = await run(fx<AnySpec>("list_demo.json"), [80, 20], [{ key: "/" }, { key: "x" }]);
    expect(r.text).toContain("/x");
  });
});

describe('esc = "close" through the host', () => {
  test("Esc ends the window, the legend says q/Esc, and without the option Esc does nothing", async () => {
    const spec = { ...fx<Record<string, unknown>>("table_demo.json"), esc: "close" } as unknown as AnySpec;
    const dir = mkdtempSync(join(tmpdir(), "otn-frame-"));
    dirs.push(dir);
    const r = await runScript({ spec, script: [{ frame: "before" }, { key: "escape" }], framesDir: dir, theme, size: { w: 76, h: 14 } });
    expect(readFileSync(join(dir, "before.txt"), "utf8")).toContain("q/Esc close");
    expect(r.effects).toContainEqual({ type: "quit" });
    const plain = await run(fx<AnySpec>("table_demo.json"), [76, 14], [{ key: "escape" }]);
    expect(plain.effects).toEqual([]);
    expect(plain.text).not.toContain("q/Esc");
  });
});
