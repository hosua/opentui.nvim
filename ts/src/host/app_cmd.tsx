// `opentui-nvim app <entry>`: run a plugin app as a window of Neovim (ui.app), or standalone in a
// terminal. The entry is a .ts/.tsx file whose default export (or `main`) is a function that takes
// the args object and returns the screen. It may import everything `run` allows.
import { existsSync, readFileSync, statSync } from "node:fs";
import { resolve } from "node:path";
import { pathToFileURL } from "node:url";
import { parseArgs } from "node:util";
import type { AppMain } from "../lib/app.tsx";
import { openRpc } from "../lib/rpc.ts";
import { DEFAULT_THEME, loadThemeFile } from "../lib/theme.ts";
import { exitWhenNeovimGoes } from "./lifecycle.ts";

export const APP_HELP = `Usage: opentui-nvim app <entry.tsx> [options]

Run a plugin app. Inside Neovim (ui.app) the window's args, theme and events come from Lua over
the live channel; outside it the app runs standalone with its own border.

The entry's default export (or an export named main) is called with the args object and returns
the screen. It may import @opentui/*, react and "opentui-nvim" (with subpaths such as
"opentui-nvim/app" and "opentui-nvim/ui"); no node_modules is needed next to it.

Options:
  --args=<json>          the args object (standalone; Neovim sends its own)
  --args-file=<file>     the same, read from a file
  --title=<text>         the title (standalone)
  --theme=<file.json>    pin the colour tokens (default: the built-in dark palette)
  --script=<keys.json>   run without a terminal: apply the steps, write a frame per "frame" step
  --frames=<dir>         where --script writes frames/*.txt and effects.json
  --size=<WxH>           size for --script (default 80x24)
  -h, --help             show this help

Script (keys.json): a JSON array of steps, run in order:
  {"key":"j"}  {"keys":["j","j"]}  {"wait":"idle"}  {"resize":[60,20]}  {"click":[x,y]}  {"frame":"name"}
  {"emit":"files","payload":{"count":3}}   what Lua's h:emit("files", {count = 3}) sends (payload optional)
Key names: a printable character, C-d, S-down, S-up, return, escape, tab, space, up, down, left,
right, backspace, home, end, delete. A "frame" step writes <frames>/<name>.txt; effects.json
records how the window ended.

Exit codes: 0 ok, 1 the entry failed to load or threw, 2 bad usage.
`;

export class AppUsage extends Error {}

function json(text: string, what: string): Record<string, unknown> {
  let v: unknown;
  try {
    v = JSON.parse(text);
  } catch (e) {
    throw new AppUsage(`${what} is not valid JSON: ${e instanceof Error ? e.message : String(e)}`);
  }
  if (typeof v !== "object" || v === null || Array.isArray(v)) throw new AppUsage(`${what} must be one JSON object`);
  return v as Record<string, unknown>;
}

/** Load the entry and return its app function. Throws a readable error. */
export async function loadApp(entry: string): Promise<AppMain> {
  const path = resolve(entry);
  if (!existsSync(path) || !statSync(path).isFile()) throw new Error(`entry not found: ${path}`);
  (await import("../runtime.ts")).installRuntime();
  const mod = (await import(pathToFileURL(path).href)) as Record<string, unknown>;
  const fn = mod.default ?? mod.main;
  if (typeof fn !== "function") throw new Error(`${path} has no default export (or main) that is a function`);
  return fn as AppMain;
}

export async function runApp(argv: string[]): Promise<number> {
  const { values, positionals } = (() => {
    try {
      return parseArgs({
        args: argv,
        allowPositionals: true,
        options: {
          help: { type: "boolean", short: "h" },
          args: { type: "string" },
          "args-file": { type: "string" },
          title: { type: "string" },
          theme: { type: "string" },
          script: { type: "string" },
          frames: { type: "string" },
          size: { type: "string" },
        },
      });
    } catch (e) {
      throw new AppUsage(e instanceof Error ? e.message : String(e));
    }
  })();
  if (values.help) {
    process.stdout.write(APP_HELP);
    return 0;
  }
  if (positionals.length !== 1)
    throw new AppUsage(positionals.length === 0 ? "app needs an entry file" : `unexpected argument: ${positionals[1]}`);
  if (values.args && values["args-file"]) throw new AppUsage("--args and --args-file cannot be combined");
  const args = values.args
    ? json(values.args, "--args")
    : values["args-file"]
      ? json(readFileSync(values["args-file"], "utf8"), "--args-file")
      : undefined;
  const theme = values.theme ? loadThemeFile(values.theme) : undefined;

  let main: AppMain;
  try {
    main = await loadApp(positionals[0] as string);
  } catch (e) {
    process.stderr.write(`opentui-nvim app: ${e instanceof Error ? (e.stack ?? e.message) : String(e)}\n`);
    return 1;
  }
  const { AppHost } = await import("./App.tsx");

  if (values.script !== undefined) {
    if (!values.frames) throw new AppUsage("--script needs --frames");
    const m = /^(\d+)x(\d+)$/.exec(values.size ?? "80x24");
    if (!m) throw new AppUsage(`--size must be WxH, not "${values.size}"`);
    const { runScript } = await import("./driver.tsx");
    const size = { w: Number(m[1]), h: Number(m[2]) };
    const script = JSON.parse(readFileSync(values.script, "utf8")) as never[];
    await runScript({
      node: (onExit, rpc) => (
        <AppHost rpc={rpc} main={main} args={args ?? {}} title={values.title ?? ""} theme={theme} size={size} onExit={onExit} />
      ),
      script,
      framesDir: values.frames,
      theme: theme ?? DEFAULT_THEME,
      size,
    });
    return 0;
  }

  if (!process.stdout.isTTY) throw new AppUsage("app needs a terminal (use --script to run without one)");
  const live: { renderer?: { destroy(): void } } = {};
  const rpc = await openRpc(
    process.env,
    exitWhenNeovimGoes(() => live.renderer),
  );
  const { createCliRenderer } = await import("@opentui/core");
  const { createRoot } = await import("@opentui/react");
  const { loadSettings } = await import("../lib/settings.ts");
  const { detectTruecolor, resolveTruecolor } = await import("../lib/truecolor.ts");
  const tc = resolveTruecolor({ saved: loadSettings("opentui-nvim").truecolor, detected: detectTruecolor(process.env) });
  // Ctrl+C does nothing unless the app binds it: a window closes the way its legend says.
  const renderer = await createCliRenderer({ exitOnCtrlC: false, useMouse: true });
  live.renderer = renderer;
  const done = new Promise<void>((r) => renderer.once("destroy", () => r()));
  const exit = async (reason: string) => {
    if (rpc.live) await rpc.request("closing", { reason }, 1000).catch(() => {});
    renderer.destroy();
  };
  // An app that throws (while rendering, in a key handler, in a timer or a promise nobody caught)
  // must not leave a window that cannot be closed: say why, tell Lua, and exit non-zero so the
  // window is torn down with on_close("error") and the last lines are shown as a notice. The
  // renderer has its own listeners that only print to its console; these end the process.
  let crashed = false;
  const crash = async (e: unknown) => {
    if (crashed) return;
    crashed = true;
    const err = e instanceof Error ? e : new Error(String(e));
    if (rpc.live) await rpc.request("closing", { reason: "error" }, 500).catch(() => {});
    try {
      renderer.destroy();
    } catch {
      /* already gone */
    }
    // The renderer leaves the alternate screen asynchronously; text written before that is lost.
    await new Promise((r) => setTimeout(r, 80));
    const trace = (err.stack ?? "").split("\n").slice(1, 5).join("\n");
    process.stderr.write(`opentui-nvim app: the app crashed\n${trace ? `${trace}\n` : ""}error: ${err.message}\n`);
    process.exit(1);
  };
  process.on("uncaughtException", (e) => void crash(e));
  process.on("unhandledRejection", (e) => void crash(e));
  createRoot(renderer).render(
    <AppHost
      rpc={rpc}
      main={main}
      onCrash={(e) => void crash(e)}
      args={rpc.live ? undefined : (args ?? {})}
      title={values.title}
      theme={theme ?? { ...DEFAULT_THEME, truecolor: tc }}
      onExit={(r) => void exit(r)}
    />,
  );
  await done;
  // A crash destroys the renderer too; its own process.exit(1) must win over this normal return.
  if (crashed) await new Promise<void>(() => {});
  rpc.close();
  return 0;
}
