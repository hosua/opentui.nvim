// A plugin app typechecks against the library through tsconfig.plugin.json: every documented
// subpath ("opentui-nvim/ui" is a .tsx file, the rest are .ts) must resolve, and so must the
// bare specifier. The fixture plugin imports each one; tsc runs over it.
import { describe, expect, test } from "bun:test";
import { rmSync, writeFileSync } from "node:fs";
import { join } from "node:path";
import { MODULES } from "../src/modules.ts";

const dir = join(import.meta.dir, "fixtures/plugin");
const specs = Object.keys(MODULES).filter((n) => n === "opentui-nvim" || n.startsWith("opentui-nvim/"));

describe("plugin typecheck", () => {
  test("the subpaths under test are the documented ones", () => {
    expect(specs.length).toBeGreaterThan(12);
    expect(specs).toContain("opentui-nvim/ui");
  });

  test("tsc resolves every opentui-nvim specifier through tsconfig.plugin.json", async () => {
    const lines = specs.map((s, i) => `import * as m${i} from "${s}";`);
    lines.push(`export const all = [${specs.map((_, i) => `m${i}`).join(", ")}];`);
    // A real use of the .tsx module, so a type-only resolution failure cannot hide.
    lines.push('import { Legend } from "opentui-nvim/ui";', 'import { NAV, publishLegend } from "opentui-nvim/legend";');
    lines.push("export const el = <Legend items={NAV} width={80} tc />;", "export const wrote: boolean = publishLegend(NAV);");
    writeFileSync(join(dir, "app.tsx"), `${lines.join("\n")}\n`);
    const p = Bun.spawn(["bunx", "tsc", "--noEmit", "-p", join(dir, "tsconfig.json")], {
      cwd: join(import.meta.dir, ".."),
      stdout: "pipe",
      stderr: "pipe",
    });
    const out = await new Response(p.stdout).text();
    expect(out).toBe("");
    expect(await p.exited).toBe(0);
  });

  test("bun resolves every opentui-nvim specifier at run time through the same tsconfig", async () => {
    // bun does not fall back from a .ts path mapping to a .tsx file the way tsc does.
    const file = join(dir, "rt_tmp.ts");
    writeFileSync(file, `const specs = ${JSON.stringify(specs)};\nfor (const s of specs) await import(s);\nconsole.log(specs.length);\n`);
    try {
      const p = Bun.spawn(["bun", "run", file], { cwd: dir, stdout: "pipe", stderr: "pipe" });
      const [out, err] = await Promise.all([new Response(p.stdout).text(), new Response(p.stderr).text()]);
      expect(err).toBe("");
      expect(out.trim()).toBe(String(specs.length));
      expect(await p.exited).toBe(0);
    } finally {
      rmSync(file, { force: true });
    }
  });

  test("a subpath that does not exist fails (the test can fail)", async () => {
    writeFileSync(join(dir, "app.tsx"), 'import "opentui-nvim/nope";\n');
    const p = Bun.spawn(["bunx", "tsc", "--noEmit", "-p", join(dir, "tsconfig.json")], {
      cwd: join(import.meta.dir, ".."),
      stdout: "pipe",
      stderr: "pipe",
    });
    const out = await new Response(p.stdout).text();
    expect(await p.exited).not.toBe(0);
    expect(out).toContain("opentui-nvim/nope");
    writeFileSync(join(dir, "app.tsx"), "export {};\n");
  });
});
