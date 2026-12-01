// One React for plugin tests, with no install in the plugin. A plugin's TS dir holds two
// git-ignored symlinks into this checkout (what scripts/tui-test.mk creates):
//   .opentui     -> ts/                 (tsconfig extends ./.opentui/tsconfig.plugin.json)
//   node_modules -> ts/node_modules
// The plugin's component tests and the library files they import (opentui-nvim/ui) then resolve
// react and @opentui/* to the same real path, so hooks such as usePublishLegend work.
import { describe, expect, test } from "bun:test";
import { copyFileSync, mkdtempSync, realpathSync, rmSync, symlinkSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";

const TS = join(import.meta.dir, "..");
const FIX = join(import.meta.dir, "fixtures/plugin");

async function sh(cmd: string[], cwd: string) {
  const p = Bun.spawn(cmd, { cwd, stdout: "pipe", stderr: "pipe" });
  const [out, err, code] = await Promise.all([new Response(p.stdout).text(), new Response(p.stderr).text(), p.exited]);
  return { out, err, code };
}

/** A throwaway plugin with no package.json: the fixture's component test and the two links. */
function makePlugin(withModules: boolean) {
  const dir = mkdtempSync(join(tmpdir(), "otn-plugin-"));
  copyFileSync(join(FIX, "widget.plugin-test.tsx"), join(dir, "widget.test.tsx"));
  writeFileSync(join(dir, "tsconfig.json"), JSON.stringify({ extends: "./.opentui/tsconfig.plugin.json", include: ["*.ts", "*.tsx"] }));
  symlinkSync(TS, join(dir, ".opentui"));
  if (withModules) symlinkSync(join(TS, "node_modules"), join(dir, "node_modules"));
  return dir;
}

describe("plugin tests get one React without installing anything", () => {
  test("a plugin dir resolves react and @opentui/* to this checkout's real path", () => {
    const dir = makePlugin(true);
    try {
      for (const spec of ["react", "@opentui/react", "@opentui/core"]) {
        expect(realpathSync(Bun.resolveSync(spec, dir))).toBe(realpathSync(Bun.resolveSync(spec, join(TS, "src/lib"))));
      }
    } finally {
      rmSync(dir, { recursive: true, force: true });
    }
  });

  test("without the node_modules link the widget test fails (the control)", async () => {
    const dir = makePlugin(false);
    try {
      const r = await sh(["bun", "test"], dir);
      expect(r.code).not.toBe(0);
      expect(r.out + r.err).toMatch(/Cannot find (package|module)|Cannot resolve|not found/i);
    } finally {
      rmSync(dir, { recursive: true, force: true });
    }
  }, 120_000);

  test("with both links, usePublishLegend and useListNav pass under bun test and tsc is clean", async () => {
    const dir = makePlugin(true);
    try {
      const r = await sh(["bun", "test"], dir);
      expect(r.out + r.err).toContain("1 pass");
      expect(r.code).toBe(0);
      const tsc = await sh([join(TS, "node_modules/.bin/tsc"), "--noEmit", "-p", join(dir, "tsconfig.json")], dir);
      expect(tsc.out).toBe("");
      expect(tsc.code).toBe(0);
    } finally {
      rmSync(dir, { recursive: true, force: true });
    }
  }, 120_000);
});
