// Frame snapshots of confirm, input and form through OpenTUI's test renderer (the deterministic
// driver the binary also exposes as `host --script`), with a pinned theme file. A snapshot change
// needs a line in the PR saying why the frame changed.
import { afterAll, describe, expect, test } from "bun:test";
import { existsSync, mkdtempSync, readFileSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { runScript, type Step } from "../src/host/driver.tsx";
import type { AnySpec } from "../src/host/Host.tsx";
import { loadThemeFile } from "../src/lib/theme.ts";

const FIX = join(import.meta.dir, "fixtures");
const load = (name: string) => JSON.parse(readFileSync(join(FIX, name), "utf8")) as AnySpec;
const confirm = load("confirm_danger.json");
const input = load("input_demo.json");
const form = load("form_demo.json");
const theme = loadThemeFile(join(FIX, "theme_pinned.json"));
const dirs: string[] = [];
afterAll(() => {
  for (const d of dirs) rmSync(d, { recursive: true, force: true });
});

async function run(s: AnySpec, size: [number, number], steps: Step[] = []) {
  const dir = mkdtempSync(join(tmpdir(), "otn-frame-"));
  dirs.push(dir);
  const r = await runScript({ spec: s, script: [...steps, { frame: "f" }], framesDir: dir, theme, size: { w: size[0], h: size[1] } });
  // A window that ended on its own (Esc) never reaches the final frame step.
  return { text: existsSync(join(dir, "f.txt")) ? readFileSync(join(dir, "f.txt"), "utf8") : "", effects: r.effects };
}
const frame = async (s: AnySpec, size: [number, number], steps: Step[] = []) => (await run(s, size, steps)).text;

describe("confirm frames", () => {
  test("danger dialog: lines, then the choices, the default selected", async () => {
    const f = await frame(confirm, [44, 12]);
    expect(f).toContain("This cannot be undone.");
    expect(f).toMatchSnapshot();
  });

  test("moving the selection to the other choice", async () => {
    expect(await frame(confirm, [44, 12], [{ key: "k" }])).toMatchSnapshot();
  });

  test("answering reports the key; Esc reports nothing but quits", async () => {
    expect((await run(confirm, [44, 12], [{ key: "y" }])).effects).toEqual([{ type: "event", event: { action: "choice", value: "y" } }]);
    expect((await run(confirm, [44, 12], [{ key: "escape" }])).effects).toEqual([{ type: "quit" }]);
  });

  test("short window: the lines give way, the choices stay", async () => {
    const f = await frame(confirm, [44, 6]);
    expect(f).toContain("discard");
    expect(f).toContain("keep");
  });

  test("narrow: lines and labels are clipped with an ellipsis", async () => {
    const f = await frame(confirm, [30, 12]);
    for (const l of f.split("\n")) expect(Bun.stringWidth(l)).toBeLessThanOrEqual(30);
    expect(f).toMatchSnapshot();
  });
});

describe("input frames", () => {
  test("empty state: prompt and the default with the caret at the end", async () => {
    expect(await frame(input, [44, 6])).toMatchSnapshot();
  });

  test("typed text", async () => {
    const f = await frame(input, [44, 6], [{ keys: ["a", "b", "left"] }]);
    expect(f).toContain("feature/ab");
  });

  test("a secret is masked", async () => {
    const f = await frame({ ...input, secret: true, has_complete: false } as AnySpec, [44, 6], [{ keys: ["s", "e", "c"] }]);
    expect(f).toContain("•••••••••••");
    expect(f).not.toContain("sec");
    expect(f).toMatchSnapshot();
  });

  test("a long value scrolls so the caret stays visible", async () => {
    const f = await frame(input, [30, 6], [{ keys: [...Array(30).fill("x")] }]);
    for (const l of f.split("\n")) expect(Bun.stringWidth(l)).toBeLessThanOrEqual(30);
    expect(f).toContain("xxxxx");
    expect(f).not.toContain("feature");
  });

  test("submit sends the text; validation runs on every change", async () => {
    const r = await run(input, [44, 6], [{ key: "x" }, { key: "return" }]);
    expect(r.effects).toEqual([
      { type: "event", event: { action: "change", value: "feature/x" } },
      { type: "event", event: { action: "submit", value: "feature/x" } },
    ]);
  });
});

describe("too small", () => {
  test("a dialog asks for room below its own minimum, which is smaller than a list's", async () => {
    const f = await frame(input, [18, 6]);
    expect(f).toContain("20x3");
    expect(f).not.toContain("28x6");
    expect(await frame(confirm, [30, 4])).not.toContain("too small");
  });
});

describe("form frames", () => {
  test("normal: one row per field, the cursor on the first", async () => {
    expect(await frame(form, [44, 8])).toMatchSnapshot();
  });

  test("a toggle flipped and a choice cycled", async () => {
    const f = await frame(form, [44, 8], [{ keys: ["j", "space", "j", "return"] }]);
    expect(f).toContain("[ ] off");
    expect(f).toContain("‹ paranoid ›");
    expect(f).toMatchSnapshot();
  });

  test("editing a number: the error line under the field", async () => {
    const f = await frame(form, [44, 8], [{ keys: ["j", "j", "j", "return", "backspace", "9", "9", "return"] }]);
    expect(f).toContain("✗ at most 10");
    expect(f).toMatchSnapshot();
  });

  test("^S submits the values", async () => {
    const r = await run(form, [44, 8], [{ keys: ["j", "space", "C-s"] }]);
    expect(r.effects.at(-1)).toEqual({
      type: "event",
      event: { action: "submit", value: { name: "opentui", auto: false, mode: "safe", retries: 3 } },
    });
  });
});
