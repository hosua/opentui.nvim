// The driver's `patch` step plays the part of Lua answering: a preview the pane was waiting for
// shows up in the next frame. The API docs use it to draw previews and lazy nodes.
import { afterAll, expect, test } from "bun:test";
import { mkdtempSync, readFileSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { runScript } from "../src/host/driver.tsx";
import type { AnySpec } from "../src/host/Host.tsx";
import { loadThemeFile } from "../src/lib/theme.ts";

const FIX = join(import.meta.dir, "fixtures");
const spec = JSON.parse(readFileSync(join(FIX, "list_preview.json"), "utf8")) as AnySpec;
const theme = loadThemeFile(join(FIX, "theme_pinned.json"));
const dirs: string[] = [];
afterAll(() => {
  for (const d of dirs) rmSync(d, { recursive: true, force: true });
});

async function frame(script: Parameters<typeof runScript>[0]["script"]) {
  const dir = mkdtempSync(join(tmpdir(), "otn-patch-"));
  dirs.push(dir);
  await runScript({ spec, script: [...script, { frame: "f" }], framesDir: dir, theme, size: { w: 90, h: 24 } });
  return readFileSync(join(dir, "f.txt"), "utf8");
}

test("a patch step reaches the window: the preview of the row under the cursor is drawn", async () => {
  const before = await frame([{ keys: ["j", "j"] }, { wait: "idle" }]);
  expect(before).not.toContain("from Lua");
  const after = await frame([
    { keys: ["j", "j"] },
    { wait: "idle" },
    { patch: [{ path: "preview", value: { row: "wt", kind: "lines", lines: ["from Lua"] } }] },
  ]);
  expect(after).toContain("from Lua");
});
