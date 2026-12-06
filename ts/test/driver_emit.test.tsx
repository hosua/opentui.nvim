// The driver's `emit` step plays the part of Lua's `h:emit(name, payload)`: an app test sends an
// event without a hidden key in the app. Run through `opentui-nvim app --script` (runApp).
import { afterAll, beforeAll, expect, test } from "bun:test";
import { existsSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";

const dirs: string[] = [];
afterAll(() => {
  for (const d of dirs) rmSync(d, { recursive: true, force: true });
});

// The binary, in its own process: loading an app installs the runtime plugin, which must not leak into the other test files.
const BIN = join(import.meta.dir, "../../bin/opentui-nvim");
beforeAll(() => {
  if (!existsSync(BIN)) throw new Error(`${BIN} is missing: run \`make build\` first`);
});

const ENTRY = join(import.meta.dir, "fixtures/app/emit_app.tsx");

async function frames(steps: unknown[]) {
  const dir = mkdtempSync(join(tmpdir(), "otn-emit-"));
  dirs.push(dir);
  writeFileSync(join(dir, "script.json"), JSON.stringify([...steps, { frame: "f" }]));
  const p = Bun.spawn([BIN, "app", ENTRY, `--script=${join(dir, "script.json")}`, `--frames=${join(dir, "frames")}`, "--size=40x6"], {
    stdout: "pipe",
    stderr: "pipe",
  });
  const [err, code] = await Promise.all([new Response(p.stderr).text(), p.exited]);
  expect({ code, err }).toEqual({ code: 0, err: "" });
  return readFileSync(join(dir, "frames/f.txt"), "utf8");
}

test("before an emit step the app has heard nothing", async () => {
  expect(await frames([])).toContain("heard: nothing");
});

test("an emit step reaches useAppEvent with its payload", async () => {
  const f = await frames([{ emit: "files", payload: { count: 3 } }]);
  expect(f).toContain("heard: 3 files");
});

test("an emit step without a payload sends null; steps run in order", async () => {
  const f = await frames([{ emit: "files", payload: { count: 3 } }, { emit: "files" }]);
  expect(f).toContain("heard: none");
});

test("an event nobody listens for does nothing", async () => {
  const f = await frames([{ emit: "other", payload: 1 }]);
  expect(f).toContain("heard: nothing");
});

test("an unknown script step fails the run and says which step", async () => {
  const dir = mkdtempSync(join(tmpdir(), "otn-emit-"));
  dirs.push(dir);
  writeFileSync(join(dir, "script.json"), JSON.stringify([{ bogus: 1 }, { frame: "f" }]));
  const p = Bun.spawn([BIN, "app", ENTRY, `--script=${join(dir, "script.json")}`, `--frames=${join(dir, "frames")}`, "--size=40x6"], {
    stdout: "pipe",
    stderr: "pipe",
  });
  const [err, code] = await Promise.all([new Response(p.stderr).text(), p.exited]);
  expect(code).not.toBe(0);
  expect(err).toContain('unknown script step: {"bogus":1}');
  expect(existsSync(join(dir, "frames/f.txt"))).toBe(false);
});
