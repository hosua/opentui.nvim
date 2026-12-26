// Every package and entry point the binary carries, as literal dynamic imports so
// `bun build --compile` bundles them all. Three consumers read this one table:
//   - `opentui-nvim modules` imports each one and prints ok/fail,
//   - the runtime plugin maps the same names for plugin apps loaded by `run`,
//   - the tests check the binary against it.
// A loader is lazy: an app that never touches three never pays for it.
export type Loader = () => Promise<Record<string, unknown>>;

// The packages no owned plugin imports and that cost the most: Solid, three.js with WebGPU, QR codes,
// SSH. The default build leaves them out: about 33 MB smaller and roughly 9 MB less memory in every
// window process. `OPENTUI_NVIM_FULL=1 make build` bundles them (build.ts defines the flag; under
// `bun test` it is read from the environment, so tests and binary agree).
export const MODULES: Record<string, Loader> = {
  ...(process.env.OPENTUI_NVIM_FULL !== "1"
    ? {}
    : {
        "@opentui/solid": () => import("@opentui/solid"),
        "@opentui/solid/components": () => import("@opentui/solid/components"),
        "@opentui/solid/jsx-runtime": () => import("@opentui/solid/jsx-runtime"),
        "@opentui/solid/jsx-dev-runtime": () => import("@opentui/solid/jsx-dev-runtime"),
        "@opentui/keymap/solid": () => import("@opentui/keymap/solid"),
        "@opentui/qrcode": () => import("@opentui/qrcode"),
        "@opentui/qrcode/react": () => import("@opentui/qrcode/react"),
        "@opentui/qrcode/solid": () => import("@opentui/qrcode/solid"),
        "@opentui/ssh": () => import("@opentui/ssh"),
        "@opentui/three": () => import("@opentui/three"),
        "bun-webgpu": () => import("bun-webgpu"),
        three: () => import("three"),
        "three/webgpu": () => import("three/webgpu"),
        "three/tsl": () => import("three/tsl"),
        "solid-js": () => import("solid-js"),
        "solid-js/store": () => import("solid-js/store"),
      }),
  "@opentui/core": () => import("@opentui/core"),
  "@opentui/core/testing": () => import("@opentui/core/testing"),
  "@opentui/react": () => import("@opentui/react"),
  "@opentui/react/jsx-runtime": () => import("@opentui/react/jsx-runtime"),
  "@opentui/react/jsx-dev-runtime": () => import("@opentui/react/jsx-dev-runtime"),
  "@opentui/react/test-utils": () => import("@opentui/react/test-utils"),
  "@opentui/keymap": () => import("@opentui/keymap"),
  "@opentui/keymap/extras": () => import("@opentui/keymap/extras"),
  "@opentui/keymap/extras/graph": () => import("@opentui/keymap/extras/graph"),
  "@opentui/keymap/addons": () => import("@opentui/keymap/addons"),
  "@opentui/keymap/addons/opentui": () => import("@opentui/keymap/addons/opentui"),
  "@opentui/keymap/html": () => import("@opentui/keymap/html"),
  "@opentui/keymap/opentui": () => import("@opentui/keymap/opentui"),
  "@opentui/keymap/react": () => import("@opentui/keymap/react"),
  react: () => import("react"),
  "react/jsx-runtime": () => import("react/jsx-runtime"),
  "react/jsx-dev-runtime": () => import("react/jsx-dev-runtime"),
  mdream: () => import("./mdream.ts"),
  // The shared library: one specifier plus one per module.
  "opentui-nvim": () => import("./lib/index.ts"),
  "opentui-nvim/app": () => import("./lib/app.tsx"),
  "opentui-nvim/colors": () => import("./lib/colors.ts"),
  "opentui-nvim/fuzzy": () => import("./lib/fuzzy.ts"),
  "opentui-nvim/history": () => import("./lib/history.ts"),
  "opentui-nvim/keys": () => import("./lib/keys.ts"),
  "opentui-nvim/layout": () => import("./lib/layout.ts"),
  "opentui-nvim/legend": () => import("./lib/legend.ts"),
  "opentui-nvim/md_links": () => import("./lib/md_links.ts"),
  "opentui-nvim/mdreader": () => import("./lib/mdreader.tsx"),
  "opentui-nvim/mdview": () => import("./lib/mdview.tsx"),
  "opentui-nvim/nav": () => import("./lib/nav.ts"),
  "opentui-nvim/options": () => import("./lib/options.ts"),
  "opentui-nvim/palette": () => import("./lib/palette.ts"),
  "opentui-nvim/protocol": () => import("./lib/protocol.ts"),
  "opentui-nvim/rows": () => import("./lib/rows.ts"),
  "opentui-nvim/rpc": () => import("./lib/rpc.ts"),
  "opentui-nvim/settings": () => import("./lib/settings.ts"),
  "opentui-nvim/theme": () => import("./lib/theme.ts"),
  "opentui-nvim/truecolor": () => import("./lib/truecolor.ts"),
  "opentui-nvim/tree": () => import("./lib/tree.tsx"),
  "opentui-nvim/ui": () => import("./lib/ui.tsx"),
};

export interface ModuleResult {
  name: string;
  ok: boolean;
  error?: string;
}

/** Import every module (or the ones named) and report each outcome. Never throws. */
export async function checkModules(names: string[] = Object.keys(MODULES)): Promise<ModuleResult[]> {
  const out: ModuleResult[] = [];
  for (const name of names) {
    const load = MODULES[name];
    if (!load) {
      out.push({ name, ok: false, error: "not in the module table" });
      continue;
    }
    try {
      const m = await load();
      out.push(Object.keys(m).length > 0 ? { name, ok: true } : { name, ok: false, error: "imported but exports nothing" });
    } catch (e) {
      out.push({ name, ok: false, error: e instanceof Error ? e.message.split("\n")[0] : String(e) });
    }
  }
  return out;
}
