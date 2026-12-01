// Runtime plugin support: plugin apps loaded by `run` share the host's singletons
// (core, react, keymap, ...) and need no node_modules next to them. One installer only
// (React's): see DECISIONS.md for what that means for Solid.

import * as otJsxDev from "@opentui/react/jsx-dev-runtime";
import * as otJsx from "@opentui/react/jsx-runtime";
import { ensureRuntimePluginSupport } from "@opentui/react/runtime-plugin-support/configure";
import { plugin } from "bun";
import * as reactJsxDev from "react/jsx-dev-runtime";
import * as reactJsx from "react/jsx-runtime";
import { MODULES } from "./modules.ts";

// The installer already maps core, core/testing, react, react/jsx-*, so those stay out.
const DEFAULT_MAPPED = new Set([
  "@opentui/core",
  "@opentui/core/testing",
  "@opentui/react",
  "@opentui/react/jsx-runtime",
  "@opentui/react/jsx-dev-runtime",
  "react",
  "react/jsx-runtime",
  "react/jsx-dev-runtime",
]);

/** Everything a plugin may import that the React installer does not map by itself. */
export function additionalModules(): Record<string, () => Promise<Record<string, unknown>>> {
  const extra: Record<string, () => Promise<Record<string, unknown>>> = {};
  for (const [name, load] of Object.entries(MODULES)) {
    if (!DEFAULT_MAPPED.has(name)) extra[name] = load;
  }
  return extra;
}

let jsxInstalled = false;

/**
 * Bun adds `import "react/jsx-dev-runtime"` (or the jsxImportSource one) to a tsx file
 * AFTER the runtime plugin rewrote its imports, so that generated import is not mapped.
 * Register the four JSX runtime specifiers as virtual modules so a tsx entry needs
 * neither a tsconfig nor node_modules.
 */
function installJsxModules(): void {
  if (jsxInstalled) return;
  jsxInstalled = true;
  plugin({
    name: "opentui-nvim-jsx",
    setup(build) {
      const virtual = (name: string, exports: Record<string, unknown>) => build.module(name, () => ({ exports, loader: "object" }));
      virtual("react/jsx-runtime", reactJsx);
      virtual("react/jsx-dev-runtime", reactJsxDev);
      virtual("@opentui/react/jsx-runtime", otJsx);
      virtual("@opentui/react/jsx-dev-runtime", otJsxDev);
    },
  });
}

export function installRuntime(): boolean {
  installJsxModules();
  return ensureRuntimePluginSupport({
    additional: additionalModules(),
    preserve: ["react/jsx-runtime", "react/jsx-dev-runtime", "@opentui/react/jsx-runtime", "@opentui/react/jsx-dev-runtime"],
  });
}
