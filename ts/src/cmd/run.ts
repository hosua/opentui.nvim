// `run <entry> [-- args...]`: load a plugin's app file at runtime. The plugin imports
// @opentui/*, react, keymap, three, qrcode, ssh, mdream and "opentui-nvim" from the host.
import { existsSync, statSync } from "node:fs";
import { resolve } from "node:path";
import { pathToFileURL } from "node:url";

export const RUN_HELP = `Usage: opentui-nvim run <entry.ts|tsx|js|jsx> [-- args...]

Load a plugin's app and run it inside this binary. The entry may import
@opentui/core, @opentui/react, @opentui/keymap(/react, /solid, ...), @opentui/qrcode,
@opentui/ssh, @opentui/three, @opentui/solid (precompiled only), react, solid-js, three,
mdream and "opentui-nvim" (the shared library, with subpaths such as "opentui-nvim/ui").
No node_modules is needed next to the entry.

The entry module runs the app at its top level. Inside it process.argv.slice(2) is the
list of args after "--". An entry may also export main(args): it is called with them,
and a returned number becomes the exit code.

Options:
  -h, --help       show this help

Exit codes: 0 ok, 1 the entry failed to load or threw, 2 bad usage.
`;

export async function runEntry(entry: string, args: string[]): Promise<number> {
  const path = resolve(entry);
  if (!existsSync(path) || !statSync(path).isFile()) {
    process.stderr.write(`opentui-nvim run: entry not found: ${path}\n`);
    return 1;
  }
  // loaded here, not at the top: it pulls in @opentui/react, which `version`, `host` and `html2md` never need
  (await import("../runtime.ts")).installRuntime();
  process.argv = [process.argv[0] as string, path, ...args];
  let mod: Record<string, unknown>;
  try {
    mod = (await import(pathToFileURL(path).href)) as Record<string, unknown>;
  } catch (e) {
    process.stderr.write(`opentui-nvim run: ${path} failed to load: ${e instanceof Error ? (e.stack ?? e.message) : String(e)}\n`);
    return 1;
  }
  if (typeof mod.main === "function") {
    try {
      const code = await (mod.main as (a: string[]) => unknown)(args);
      return typeof code === "number" ? code : 0;
    } catch (e) {
      process.stderr.write(`opentui-nvim run: main() threw: ${e instanceof Error ? (e.stack ?? e.message) : String(e)}\n`);
      return 1;
    }
  }
  // The app drives its own lifetime (a renderer keeps the process alive and calls exit).
  return -1;
}
