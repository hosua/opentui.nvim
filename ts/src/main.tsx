// opentui-nvim: the one compiled host every OpenTUI-based nvim plugin shares.
//   run <entry>     load a plugin's app    html2md ...   mdream conversion
//   md view ...     markdown viewer        modules       list what is inside
import "./no_user_timing.ts"; // first: React reads `console.timeStamp` when it loads
import { readFileSync } from "node:fs";
import { parseArgs } from "node:util";
import { convert, FetchError, fetchText, HTML2MD_HELP, REDIRECT_MODES, type Redirects, readStdin, urlToMarkdown } from "./cmd/html2md.ts";
import { RUN_HELP, runEntry } from "./cmd/run.ts";
import { installGcPacer } from "./gc_pace.ts";
import { installMemlog } from "./memlog.ts";
import { checkModules } from "./modules.ts";
import { VERSION } from "./version.ts";

const HELP = `opentui-nvim ${VERSION}: the shared OpenTUI host for nvim plugins

Usage: opentui-nvim <command> [options]

Commands:
  run <entry> [-- args...]   load a plugin app (.ts/.tsx) at runtime
  app <entry> [options]      run a plugin app as a Neovim window (ui.app)
  html2md [--url|--file|-]   convert HTML to markdown with mdream
  md view [--file|--url|-]   full-screen vim-like markdown viewer
  host [--spec=...]          generic window host for Lua specs (see host --help)
  modules [--json]           import every bundled package and print ok/fail
  version                    print the version

Options:
  -h, --help                 show this help (also: opentui-nvim <command> --help)
  -V, --version              print the version

Exit codes: 0 ok, 1 runtime failure, 2 bad usage.
`;

class Usage extends Error {}

/** Validate --redirects; a bad value is a usage error. */
function redirectsOf(v: string | undefined): Redirects | undefined {
  if (v === undefined) return undefined;
  if (!(REDIRECT_MODES as readonly string[]).includes(v))
    throw new Usage(`--redirects must be one of ${REDIRECT_MODES.join(", ")}, not "${v}"`);
  return v as Redirects;
}

const err = (m: string) => process.stderr.write(`opentui-nvim: ${m}\n`);

const HELP_OPT = { help: { type: "boolean", short: "h" } } as const;

/** Run parseArgs and turn its errors into a usage error (exit code 2). */
function usage<T>(fn: () => T): T {
  try {
    return fn();
  } catch (e) {
    throw new Usage(e instanceof Error ? e.message : String(e));
  }
}

async function cmdHtml2md(args: string[]): Promise<number> {
  const { values, positionals } = usage(() =>
    parseArgs({
      args,
      allowPositionals: true,
      options: {
        ...HELP_OPT,
        url: { type: "string" },
        file: { type: "string" },
        select: { type: "string", multiple: true },
        main: { type: "boolean" },
        clean: { type: "boolean" },
        origin: { type: "string" },
        redirects: { type: "string" },
      },
    }),
  );
  if (values.help) {
    process.stdout.write(HTML2MD_HELP);
    return 0;
  }
  const extra = positionals.filter((p) => p !== "-");
  if (extra.length > 0) throw new Usage(`unexpected argument: ${extra[0]}`);
  if (values.url && values.file) throw new Usage("--url and --file cannot be combined");
  const o = { origin: values.origin ?? values.url, select: values.select, main: values.main, clean: values.clean };
  let md: string;
  if (values.url) {
    const redirects = redirectsOf(values.redirects);
    try {
      const got = await fetchText(values.url, redirects);
      md = got.markdown ? got.body : convert(got.body, o);
    } catch (e) {
      if (!(e instanceof FetchError)) throw e;
      err(e.message);
      return 1;
    }
  } else {
    let html: string;
    if (values.file) {
      try {
        html = readFileSync(values.file, "utf8");
      } catch (e) {
        err(`cannot read ${values.file}: ${e instanceof Error ? e.message : String(e)}`);
        return 1;
      }
    } else html = await readStdin();
    md = convert(html, o);
  }
  process.stdout.write(md.endsWith("\n") ? md : `${md}\n`);
  return 0;
}

async function cmdMd(args: string[]): Promise<number> {
  const [sub, ...rest] = args;
  if (sub === undefined || sub === "-h" || sub === "--help") {
    const { MD_HELP } = await import("./cmd/mdview.tsx");
    process.stdout.write(MD_HELP);
    return sub === undefined ? 2 : 0;
  }
  if (sub !== "view") throw new Usage(`unknown md subcommand "${sub}" (have: view)`);
  const { values, positionals } = usage(() =>
    parseArgs({
      args: rest,
      allowPositionals: true,
      options: {
        ...HELP_OPT,
        file: { type: "string" },
        url: { type: "string" },
        title: { type: "string" },
        cache: { type: "string" },
        refresh: { type: "boolean" },
        redirects: { type: "string" },
        select: { type: "string", multiple: true },
        main: { type: "boolean" },
        "no-legend": { type: "boolean" },
        truecolor: { type: "boolean" },
        "no-truecolor": { type: "boolean" },
      },
    }),
  );
  const { MD_HELP, MdView } = await import("./cmd/mdview.tsx");
  if (values.help) {
    process.stdout.write(MD_HELP);
    return 0;
  }
  const extra = positionals.filter((p) => p !== "-");
  if (extra.length > 0) throw new Usage(`unexpected argument: ${extra[0]}`);
  if (values.url && values.file) throw new Usage("--url and --file cannot be combined");

  let content: string;
  let title = values.title;
  try {
    if (values.url) {
      content = await urlToMarkdown(values.url, {
        cache: values.cache,
        refresh: values.refresh,
        redirects: redirectsOf(values.redirects),
        select: values.select,
        main: values.main,
      });
      title ??= values.url;
    } else if (values.file) {
      content = readFileSync(values.file, "utf8");
      title ??= values.file.split("/").pop();
    } else {
      content = await readStdin();
    }
  } catch (e) {
    err(e instanceof Error ? e.message : String(e));
    return 1;
  }
  title ??= /^#\s+(.+)$/m.exec(content)?.[1] ?? "markdown";
  if (!process.stdout.isTTY) {
    err("md view needs a terminal (use html2md to print markdown)");
    return 1;
  }

  const { createCliRenderer } = await import("@opentui/core");
  const { createRoot } = await import("@opentui/react");
  const { loadSettings } = await import("./lib/settings.ts");
  const { detectTruecolor, resolveTruecolor } = await import("./lib/truecolor.ts");
  const flag = values.truecolor ? true : values["no-truecolor"] ? false : undefined;
  const tc = resolveTruecolor({ flag, saved: loadSettings("opentui-nvim").truecolor, detected: detectTruecolor(process.env) });
  const renderer = await createCliRenderer({ exitOnCtrlC: true, useMouse: true });
  const done = new Promise<void>((resolve) => renderer.once("destroy", () => resolve()));
  createRoot(renderer).render(
    <MdView content={content} title={title} legend={!values["no-legend"]} truecolor={tc} onQuit={() => renderer.destroy()} />,
  );
  await done;
  return 0;
}

async function cmdModules(args: string[]): Promise<number> {
  const { values } = usage(() => parseArgs({ args, options: { ...HELP_OPT, json: { type: "boolean" } } }));
  if (values.help) {
    process.stdout.write(
      "Usage: opentui-nvim modules [--json]\n\nImport every bundled package and print one line each (ok or fail).\nExit code 1 when any import fails.\n",
    );
    return 0;
  }
  const results = await checkModules();
  if (values.json) process.stdout.write(`${JSON.stringify(results)}\n`);
  else for (const r of results) process.stdout.write(r.ok ? `ok    ${r.name}\n` : `fail  ${r.name}: ${r.error}\n`);
  return results.every((r) => r.ok) ? 0 : 1;
}

async function main(argv: string[]): Promise<number> {
  const [cmd, ...rest] = argv;
  switch (cmd) {
    case undefined:
      process.stderr.write(HELP);
      return 2;
    case "-h":
    case "--help":
    case "help":
      process.stdout.write(HELP);
      return 0;
    case "-V":
    case "--version":
    case "version":
      process.stdout.write(`opentui-nvim ${VERSION}\n`);
      return 0;
    case "run": {
      const dash = rest.indexOf("--");
      const head = dash < 0 ? rest : rest.slice(0, dash);
      const tail = dash < 0 ? [] : rest.slice(dash + 1);
      if (head.includes("-h") || head.includes("--help")) {
        process.stdout.write(RUN_HELP);
        return 0;
      }
      if (head.length !== 1) throw new Usage(head.length === 0 ? "run needs an entry file" : `unexpected argument: ${head[1]}`);
      return await runEntry(head[0] as string, tail);
    }
    case "app": {
      const { runApp, AppUsage } = await import("./host/app_cmd.tsx");
      try {
        return await runApp(rest);
      } catch (e) {
        if (e instanceof AppUsage) throw new Usage(e.message);
        throw e;
      }
    }
    case "html2md":
      return await cmdHtml2md(rest);
    case "md":
      return await cmdMd(rest);
    case "modules":
      return await cmdModules(rest);
    case "host": {
      const { runHost, HostUsage } = await import("./host/main.tsx");
      try {
        return await runHost(rest);
      } catch (e) {
        if (e instanceof HostUsage) throw new Usage(e.message);
        throw e;
      }
    }
    default:
      throw new Usage(`unknown command "${cmd}"`);
  }
}

installMemlog();
// the commands that keep a window open (see gc_pace.ts)
if (["run", "app", "host", "md"].includes(process.argv[2] ?? "")) installGcPacer();
try {
  const code = await main(process.argv.slice(2));
  // -1: `run` handed control to the app, which ends the process itself.
  // `exitWhenNeovimGoes` leaves exit code 1 in process.exitCode; a bare 0 must not hide it
  if (code >= 0) process.exit(code || (process.exitCode as number | undefined) || 0);
} catch (e) {
  if (e instanceof Usage) {
    err(`${e.message}\ntry \`opentui-nvim --help\``);
    process.exit(2);
  }
  err(e instanceof Error ? (e.stack ?? e.message) : String(e));
  process.exit(1);
}
