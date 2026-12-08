// `opentui-nvim host`: the generic window host. Inside Neovim it connects to $NVIM, says hello,
// and draws what `mount` brings. Given `--spec` it draws that spec standalone, with its own
// border, title and legend. With `--script` it is the deterministic driver (see driver.tsx).
import { readFileSync } from "node:fs";
import { parseArgs } from "node:util";
import { noRpc, openRpc } from "../lib/rpc.ts";
import { DEFAULT_THEME, loadThemeFile } from "../lib/theme.ts";
import type { AnySpec } from "./Host.tsx";
import { exitWhenNeovimGoes } from "./lifecycle.ts";

export const HOST_HELP = `Usage: opentui-nvim host [options]

The generic window host for Lua-declared specs (require("opentui.ui").list).

Inside Neovim (a terminal job, $NVIM and $OPENTUI_NVIM_SESSION set) it connects to Neovim and
draws what Lua sends. Outside it needs --spec.

Options:
  --spec=<file.json>     draw this spec standalone (own border, title and legend)
  --theme=<file.json>    pin the colour tokens (default: the built-in dark palette)
  --script=<keys.json>   run without a terminal: apply the steps, write a frame per "frame" step
  --frames=<dir>         where --script writes frames/*.txt and effects.json
  --size=<WxH>           size for --script (default 80x24)
  -h, --help             show this help

Script steps: {"key":"j"} {"keys":["j","j"]} {"wait":"idle"} {"resize":[60,20]} {"click":[x,y]} {"frame":"name"}
  {"patch":[{"path":"preview","value":...}]}  what Lua would answer: a patch message (preview, rows, ...)
Key names: j, J, C-d, S-down, return, escape, tab, space, up, down, backspace.
Exit codes: 0 ok, 1 runtime failure, 2 bad usage.
`;

export class HostUsage extends Error {}

function readJson<T>(path: string, what: string): T {
  try {
    return JSON.parse(readFileSync(path, "utf8")) as T;
  } catch (e) {
    throw new HostUsage(`cannot read ${what} ${path}: ${e instanceof Error ? e.message : String(e)}`);
  }
}

export async function runHost(args: string[]): Promise<number> {
  const { values } = (() => {
    try {
      return parseArgs({
        args,
        options: {
          help: { type: "boolean", short: "h" },
          spec: { type: "string" },
          theme: { type: "string" },
          script: { type: "string" },
          frames: { type: "string" },
          size: { type: "string" },
        },
      });
    } catch (e) {
      throw new HostUsage(e instanceof Error ? e.message : String(e));
    }
  })();
  if (values.help) {
    process.stdout.write(HOST_HELP);
    return 0;
  }
  const theme = values.theme
    ? (() => {
        try {
          return loadThemeFile(values.theme);
        } catch (e) {
          throw new HostUsage(`cannot read theme ${values.theme}: ${e instanceof Error ? e.message : String(e)}`);
        }
      })()
    : undefined;
  const spec = values.spec ? readJson<AnySpec>(values.spec, "spec") : undefined;

  if (values.script !== undefined) {
    if (!spec) throw new HostUsage("--script needs --spec");
    if (!values.frames) throw new HostUsage("--script needs --frames");
    const m = /^(\d+)x(\d+)$/.exec(values.size ?? "80x24");
    if (!m) throw new HostUsage(`--size must be WxH, not "${values.size}"`);
    const { runScript } = await import("./driver.tsx");
    const script = readJson<never[]>(values.script, "script");
    await runScript({ spec, script, framesDir: values.frames, theme: theme ?? DEFAULT_THEME, size: { w: Number(m[1]), h: Number(m[2]) } });
    return 0;
  }

  if (!process.stdout.isTTY) throw new HostUsage("host needs a terminal (use --script to run without one)");
  const live: { renderer?: { destroy(): void } } = {};
  const rpc = spec
    ? noRpc()
    : await openRpc(
        process.env,
        exitWhenNeovimGoes(() => live.renderer),
      );
  if (!spec && !rpc.live) throw new HostUsage("host needs --spec outside Neovim ($NVIM and $OPENTUI_NVIM_SESSION are not set)");

  const { createCliRenderer } = await import("@opentui/core");
  const { createRoot } = await import("@opentui/react");
  const { loadSettings } = await import("../lib/settings.ts");
  const { detectTruecolor, resolveTruecolor } = await import("../lib/truecolor.ts");
  const { HostApp } = await import("./Host.tsx");
  const tc = resolveTruecolor({ saved: loadSettings("opentui-nvim").truecolor, detected: detectTruecolor(process.env) });
  const base = theme ?? { ...DEFAULT_THEME, truecolor: tc };
  // Ctrl+C is not in any host legend, so it does nothing (07: unlisted keys do nothing). q/Esc close.
  const renderer = await createCliRenderer({ exitOnCtrlC: false, useMouse: true });
  live.renderer = renderer;
  const code = 0;
  const done = new Promise<void>((resolve) => renderer.once("destroy", () => resolve()));
  const exit = async (reason: string) => {
    // `closing` goes first and is awaited, so Lua has the reason before the process ends.
    if (rpc.live) await rpc.request("closing", { reason }, 1000).catch(() => {});
    renderer.destroy();
  };
  createRoot(renderer).render(<HostApp rpc={rpc} spec={spec} theme={base} onExit={(r) => void exit(r)} />);
  await done;
  rpc.close();
  return code;
}
