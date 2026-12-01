// Bun preload for a plugin's own `bun test` / `bun run`: make the shared library use the
// plugin's copy of every singleton package (react, @opentui/react, @opentui/core, ...).
//
// Plugin code imports "opentui-nvim/ui", which tsconfig paths point at this checkout's
// ts/src/lib. Those files import react and @opentui/react, and bun resolves them from this
// checkout's node_modules, so a hook such as usePublishLegend runs on a second React and fails
// with "resolveDispatcher() is null" (and a second @opentui/react has no renderer context).
// Inside the compiled binary there is only one copy; this gives plugin tests the same property.
//
// How: when bun loads a file of the library (ts/src/lib), every import of a singleton package
// is rewritten to the absolute path the PLUGIN resolves it to from its own root
// (OPENTUI_NVIM_PLUGIN_ROOT, default: the current directory, where `bun test` runs). Packages
// the library does not import itself (core, keymap, ...) are reached through the plugin's copy
// of @opentui/react, so one copy of each ends up in the process. A package the plugin does not
// have keeps the library's copy.
//
// Bun's onResolve and build.module cannot do this: onResolve is skipped for static imports of
// installed packages, and a virtual module cannot load @opentui/core (top-level await).
import { readFileSync } from "node:fs";
import { plugin } from "bun";

const LIB = `${import.meta.dir}/src/lib/`;
const ROOT = process.env.OPENTUI_NVIM_PLUGIN_ROOT ?? process.cwd();

/** Packages that must exist once per process. */
export const SINGLETON =
  /^(react|react-dom|react-reconciler|scheduler|solid-js|three|@opentui\/(core|react|solid|keymap|qrcode|ssh|three))(\/|$)/;

const IMPORT = /(\bfrom\s*|\bimport\s*\(?\s*|\brequire\s*\(\s*)(["'])([^"']+)\2/g;

/** Rewrite singleton specifiers in `source` to the paths `resolve` gives; the rest is untouched. Pure. */
export function rewrite(source: string, resolve: (spec: string) => string | undefined): string {
  return source.replace(IMPORT, (whole, head: string, q: string, spec: string) => {
    if (!SINGLETON.test(spec)) return whole;
    const path = resolve(spec);
    return path ? `${head}${q}${path}${q}` : whole;
  });
}

const resolveFromPlugin = (spec: string): string | undefined => {
  try {
    return Bun.resolveSync(spec, ROOT);
  } catch {
    return undefined;
  }
};

plugin({
  name: "opentui-nvim-singletons",
  setup(build) {
    const filter = new RegExp(`^${LIB.replace(/[.*+?^${}()|[\]\\]/g, "\\$&")}.*\\.tsx?$`);
    build.onLoad({ filter }, (args) => {
      return { contents: rewrite(readFileSync(args.path, "utf8"), resolveFromPlugin), loader: args.path.endsWith("x") ? "tsx" : "ts" };
    });
  },
});
