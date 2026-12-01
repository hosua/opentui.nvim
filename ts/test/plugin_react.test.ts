// One React for plugin tests. A plugin lives outside this checkout with its own node_modules;
// its component tests import hooks from "opentui-nvim/ui" (this checkout's src/lib). Without
// preload.ts those files get a second React ("resolveDispatcher() is null"); with the recipe in
// the README, a component test using usePublishLegend and useListNav passes.
import { describe, expect, test } from "bun:test";
import { copyFileSync, mkdtempSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { rewrite, SINGLETON } from "../preload.ts";

const TS = join(import.meta.dir, "..");
const FIX = join(import.meta.dir, "fixtures/plugin");

async function sh(cmd: string[], cwd: string) {
  const p = Bun.spawn(cmd, { cwd, stdout: "pipe", stderr: "pipe" });
  const [out, err, code] = await Promise.all([new Response(p.stdout).text(), new Response(p.stderr).text(), p.exited]);
  return { out, err, code };
}

/** A throwaway plugin: the fixture's package.json, tsconfig and component test, deps installed. */
async function makePlugin(withRecipe: boolean) {
  const dir = mkdtempSync(join(tmpdir(), "otn-plugin-"));
  copyFileSync(join(FIX, "package.json"), join(dir, "package.json"));
  copyFileSync(join(FIX, "widget.plugin-test.tsx"), join(dir, "widget.test.tsx"));
  writeFileSync(join(dir, "tsconfig.json"), JSON.stringify({ extends: join(TS, "tsconfig.plugin.json"), include: ["*.ts", "*.tsx"] }));
  // The recipe: a bunfig.toml that preloads the library's preload.ts for `bun test`.
  if (withRecipe) writeFileSync(join(dir, "bunfig.toml"), `[test]\npreload = ["${join(TS, "preload.ts")}"]\n`);
  const install = await sh(["bun", "install"], dir);
  if (install.code !== 0) throw new Error(`bun install failed in ${dir}: ${install.err}`);
  return dir;
}

describe("plugin tests get one React", () => {
  test("rewrite() redirects only singleton specifiers", () => {
    const src =
      'import { useKeyboard } from "@opentui/react";\nimport type { ReactNode } from "react";\nimport { x } from "./nav.ts";\nimport fs from "node:fs";\nconst a = await import("react/jsx-runtime");\n';
    const out = rewrite(src, (s) => `/p/${s}`);
    expect(out).toContain('from "/p/@opentui/react"');
    expect(out).toContain('from "/p/react"');
    expect(out).toContain('import("/p/react/jsx-runtime")');
    expect(out).toContain('from "./nav.ts"');
    expect(out).toContain('from "node:fs"');
    expect(rewrite(src, () => undefined)).toBe(src); // plugin without the package: unchanged
    expect(SINGLETON.test("reactive-thing")).toBe(false);
    expect(SINGLETON.test("@opentui/core/testing")).toBe(true);
  });

  test("without the recipe the hooks break on a second React (the control)", async () => {
    const dir = await makePlugin(false);
    try {
      const r = await sh(["bun", "test"], dir);
      expect(r.code).not.toBe(0);
      expect(r.out + r.err).toMatch(/dispatcher|resolveDispatcher|null is not an object/);
    } finally {
      rmSync(dir, { recursive: true, force: true });
    }
  }, 120_000);

  test("with bunfig.toml preloading preload.ts, usePublishLegend and useListNav work under bun test", async () => {
    const dir = await makePlugin(true);
    try {
      const r = await sh(["bun", "test"], dir);
      expect(r.out + r.err).toContain("1 pass");
      expect(r.code).toBe(0);
      // and it typechecks against the library
      const tsc = await sh([join(TS, "node_modules/.bin/tsc"), "--noEmit", "-p", join(dir, "tsconfig.json")], dir);
      expect(tsc.out).toBe("");
    } finally {
      rmSync(dir, { recursive: true, force: true });
    }
  }, 120_000);
});
