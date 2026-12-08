// The compiled binary (../bin/opentui-nvim, built by `make build`): every bundled module
// imports, html2md converts a fixture, `run` loads a plugin app with no node_modules, and
// bad usage fails with the documented exit codes.
import { afterAll, beforeAll, describe, expect, test } from "bun:test";
import { copyFileSync, existsSync, mkdtempSync, readdirSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { MODULES } from "../src/modules.ts";
import { VERSION } from "../src/version.ts";

const BIN = join(import.meta.dir, "../../bin/opentui-nvim");
const FIX = join(import.meta.dir, "fixtures");
/** Default (slim) build: the binary has no Solid, three.js, WebGPU, QR codes or SSH. `OPENTUI_NVIM_FULL=1 make test` tests the full one. */
const SLIM = process.env.OPENTUI_NVIM_FULL !== "1";

async function bin(args: string[], o: { cwd?: string; stdin?: string } = {}) {
  const p = Bun.spawn([BIN, ...args], {
    cwd: o.cwd,
    stdin: o.stdin === undefined ? "ignore" : new Blob([o.stdin]),
    stdout: "pipe",
    stderr: "pipe",
  });
  const [out, err, code] = await Promise.all([new Response(p.stdout).text(), new Response(p.stderr).text(), p.exited]);
  return { out, err, code };
}

beforeAll(() => {
  if (!existsSync(BIN)) throw new Error(`${BIN} is missing: run \`make build\` first`);
});

describe("opentui-nvim binary", () => {
  test("version and help", async () => {
    expect((await bin(["version"])).out).toBe(`opentui-nvim ${VERSION}\n`);
    const h = await bin(["--help"]);
    expect(h.code).toBe(0);
    for (const word of ["run", "html2md", "md view", "modules", "host"]) expect(h.out).toContain(word);
    expect((await bin(["host", "--help"])).out).toContain("--script=<keys.json>");
    expect((await bin(["run", "--help"])).out).toContain("process.argv.slice(2)");
    expect((await bin(["md", "view", "--help"])).out).toContain("--no-legend");
    expect((await bin(["html2md", "--help"])).out).toContain("--select");
  });

  test("modules: every package and entry point is inside the binary and imports", async () => {
    // Run from an empty directory: nothing can resolve from node_modules.
    const dir = mkdtempSync(join(tmpdir(), "otn-"));
    try {
      const r = await bin(["modules", "--json"], { cwd: dir });
      const results = JSON.parse(r.out) as { name: string; ok: boolean; error?: string }[];
      expect(results.filter((x) => !x.ok)).toEqual([]);
      expect(results.map((x) => x.name).sort()).toEqual(Object.keys(MODULES).sort());
      expect(r.code).toBe(0);
      const text = await bin(["modules"], { cwd: dir });
      // the default build leaves out the heavy packages; `OPENTUI_NVIM_FULL=1 make test` checks them
      if (!SLIM) {
        expect(text.out).toContain("ok    @opentui/three");
        expect(text.out).toContain("ok    bun-webgpu");
      } else {
        expect(text.out).not.toContain("@opentui/three");
      }
      expect(text.out).not.toContain("fail ");
    } finally {
      rmSync(dir, { recursive: true, force: true });
    }
  });

  test("html2md converts a file, stdin and honours --main, --select and --origin", async () => {
    const file = join(FIX, "page.html");
    const all = await bin(["html2md", "--file", file]);
    expect(all.code).toBe(0);
    expect(all.out).toContain("# Fixture page");
    expect(all.out).toContain("**bold**");
    expect(all.out).toContain("footer text");
    const main = await bin(["html2md", "--file", file, "--main", "--origin", "https://x.test"]);
    expect(main.out).not.toContain("footer text");
    expect(main.out).toContain("[a link](https://x.test/docs/x)");
    expect((await bin(["html2md", "--file", file, "--select", "h1"])).out.trim()).toBe("# Fixture page");
    expect((await bin(["html2md", "-"], { stdin: "<h2>piped</h2>" })).out.trim()).toBe("## piped");
  });

  test("html2md reports unreadable input (1) and bad usage (2)", async () => {
    const miss = await bin(["html2md", "--file", "/nonexistent.html"]);
    expect(miss.code).toBe(1);
    expect(miss.err).toContain("cannot read /nonexistent.html");
    const both = await bin(["html2md", "--url", "http://x", "--file", "y"]);
    expect(both.code).toBe(2);
    expect((await bin(["html2md", "--bogus"])).code).toBe(2);
  });

  test.skipIf(SLIM)("run loads a plugin app that shares the host's packages and needs no node_modules", async () => {
    const dir = mkdtempSync(join(tmpdir(), "otn-run-"));
    try {
      copyFileSync(join(FIX, "probe.tsx"), join(dir, "probe.tsx"));
      const r = await bin(["run", join(dir, "probe.tsx"), "--", "--foo", "bar baz"], { cwd: dir });
      expect(r.err).toBe("");
      expect(r.code).toBe(0);
      expect(JSON.parse(r.out)).toEqual({
        argv: ["--foo", "bar baz"],
        color: "#60A5FA",
        rgba: "function",
        keymap: "function",
        react: "function",
        qr: "function",
        md: "# x",
        nav: 1,
        line: "function",
        solid: "function",
        three: "function",
        jsx: "object",
      });
    } finally {
      rmSync(dir, { recursive: true, force: true });
    }
  });

  test("run: a missing entry is 1, a missing argument is 2, a throwing entry is 1", async () => {
    expect((await bin(["run", "/nope.tsx"])).code).toBe(1);
    expect((await bin(["run"])).code).toBe(2);
    const dir = mkdtempSync(join(tmpdir(), "otn-run-"));
    try {
      await Bun.write(join(dir, "boom.ts"), 'throw new Error("boom");\n');
      const r = await bin(["run", join(dir, "boom.ts")]);
      expect(r.code).toBe(1);
      expect(r.err).toContain("boom");
      await Bun.write(join(dir, "main.ts"), "export function main(a: string[]) { console.log(a.join(',')); return 3; }\n");
      const m = await bin(["run", join(dir, "main.ts"), "--", "x", "y"]);
      expect(m.out).toBe("x,y\n");
      expect(m.code).toBe(3);
    } finally {
      rmSync(dir, { recursive: true, force: true });
    }
  });

  test("host: the deterministic driver in the binary writes frames and effects, and matches the in-process driver", async () => {
    const dir = mkdtempSync(join(tmpdir(), "otn-host-"));
    try {
      await Bun.write(
        join(dir, "keys.json"),
        JSON.stringify([{ frame: "start" }, { keys: ["j", "j", "space", "return"] }, { wait: "idle" }, { frame: "after" }, { key: "q" }]),
      );
      const r = await bin([
        "host",
        `--spec=${join(FIX, "list_demo.json")}`,
        `--theme=${join(FIX, "theme_pinned.json")}`,
        `--script=${join(dir, "keys.json")}`,
        `--frames=${join(dir, "out")}`,
        "--size=100x30",
      ]);
      expect(r.err).toBe("");
      expect(r.code).toBe(0);
      const start = await Bun.file(join(dir, "out/start.txt")).text();
      expect(start).toContain("Demo list");
      expect(start).toContain("▸ Archived");
      expect((await Bun.file(join(dir, "out/after.txt")).text()).match(/●/g)?.length).toBe(1);
      const fx = JSON.parse(await Bun.file(join(dir, "out/effects.json")).text());
      expect(fx.exited).toBe("quit");
      expect(fx.effects.map((e: { type: string; event?: { action: string } }) => e.event?.action ?? e.type)).toEqual([
        "marks",
        "select",
        "quit",
      ]);
    } finally {
      rmSync(dir, { recursive: true, force: true });
    }
  });

  test("host: bad usage is 2, and it needs a terminal or --spec", async () => {
    expect((await bin(["host", "--script=x.json"])).code).toBe(2);
    expect((await bin(["host", "--bogus"])).code).toBe(2);
    expect((await bin(["host", `--spec=${join(FIX, "nope.json")}`])).code).toBe(2);
    const noTerm = await bin(["host"]);
    expect(noTerm.code).toBe(2);
    expect(noTerm.err).toContain("needs a terminal");
  });

  test("md view without a terminal says so; unknown commands are usage errors", async () => {
    const v = await bin(["md", "view", "--file", join(FIX, "doc.md")]);
    expect(v.code).toBe(1);
    expect(v.err).toContain("needs a terminal");
    expect((await bin(["md", "view", "--file", "/nonexistent.md"])).code).toBe(1);
    expect((await bin(["md", "frob"])).code).toBe(2);
    const bad = await bin(["frobnicate"]);
    expect(bad.code).toBe(2);
    expect(bad.err).toContain("unknown command");
    expect((await bin([])).code).toBe(2);
  });
});

describe("OPENTUI_NVIM_MEMLOG", () => {
  test("SIGUSR2 appends one JSON line with the process's memory", async () => {
    const dir = mkdtempSync(join(tmpdir(), "otn-memlog-"));
    const entry = join(dir, "idle.ts");
    const log = join(dir, "mem.jsonl");
    const up = join(dir, "up");
    // the entry runs after the host installed the handler: its marker file says it is safe to signal
    await Bun.write(
      entry,
      `import { writeFileSync } from "node:fs"; writeFileSync(${JSON.stringify(up)}, "1"); setInterval(() => {}, 1e6);\n`,
    );
    const p = Bun.spawn([BIN, "run", entry], { env: { ...process.env, OPENTUI_NVIM_MEMLOG: log }, stdout: "ignore", stderr: "ignore" });
    try {
      for (let i = 0; i < 200 && !existsSync(up); i++) await Bun.sleep(25);
      expect(existsSync(up)).toBe(true);
      p.kill("SIGUSR2");
      let line = "";
      for (let i = 0; i < 100 && !line; i++) {
        await Bun.sleep(50);
        if (existsSync(log)) line = (await Bun.file(log).text()).split("\n")[0] ?? "";
      }
      const rec = JSON.parse(line) as { mem: { rss: number }; smaps: Record<string, number>; heap: { stats: Record<string, number> } };
      expect(rec.mem.rss).toBeGreaterThan(0);
      expect(rec.smaps.Rss).toBeGreaterThan(0);
      expect(rec.smaps.Anonymous).toBeGreaterThan(0);
      expect(rec.heap.stats.heapSize).toBeGreaterThan(0);
    } finally {
      p.kill("SIGKILL");
      await p.exited;
      rmSync(dir, { recursive: true, force: true });
    }
  });
});

describe("--url: missing pages and redirects are errors, not rendered pages", () => {
  let server: ReturnType<typeof Bun.serve>;
  let base: string;
  let other: string;
  beforeAll(() => {
    server = Bun.serve({
      port: 0,
      hostname: "127.0.0.1",
      fetch(req) {
        const u = new URL(req.url);
        const to = (loc: string) => new Response(null, { status: 302, headers: { location: loc } });
        switch (u.pathname) {
          case "/ok":
            return new Response("<html><body><h1>Real page</h1></body></html>", { headers: { "content-type": "text/html" } });
          case "/doc.md":
            return new Response("# Raw markdown\n", { headers: { "content-type": "text/markdown" } });
          case "/same":
            return to("/ok");
          case "/away":
            return to(`${other}/ok`);
          case "/loop":
            return to("/loop");
          case "/gone":
            return new Response("nope", { status: 404, statusText: "Not Found" });
          default:
            return new Response("?", { status: 500 });
        }
      },
    });
    base = `http://127.0.0.1:${server.port}`;
    other = `http://localhost:${server.port}`;
  });
  afterAll(() => server.stop(true));

  test("a 200 page converts", async () => {
    const r = await bin(["html2md", "--url", `${base}/ok`]);
    expect(r.code).toBe(0);
    expect(r.out).toContain("# Real page");
    expect((await bin(["html2md", "--url", `${base}/doc.md`])).out).toBe("# Raw markdown\n");
  });

  test("a 404 is one line and exit 1, with no stack trace", async () => {
    const r = await bin(["html2md", "--url", `${base}/gone`]);
    expect(r.code).toBe(1);
    expect(r.out).toBe("");
    expect(r.err).toBe(`opentui-nvim: could not fetch ${base}/gone: HTTP 404 Not Found\n`);
  });

  test("an unreachable host is one line and exit 1", async () => {
    const r = await bin(["html2md", "--url", "http://127.0.0.1:1/x"]);
    expect(r.code).toBe(1);
    expect(r.err).toMatch(/^opentui-nvim: could not fetch http:\/\/127\.0\.0\.1:1\/x: .+\n$/);
    const bad = await bin(["html2md", "--url", "not a url"]);
    expect(bad.code).toBe(1);
    expect(bad.err).toBe("opentui-nvim: could not fetch not a url: not a valid URL\n");
  });

  test("a redirect to another host fails by default; the same host is followed", async () => {
    const away = await bin(["html2md", "--url", `${base}/away`]);
    expect(away.code).toBe(1);
    expect(away.out).toBe("");
    expect(away.err).toContain(`could not fetch ${base}/away: redirected (302) to ${other}/ok, another host`);
    expect(away.err.trim().split("\n")).toHaveLength(1);
    const same = await bin(["html2md", "--url", `${base}/same`]);
    expect(same.code).toBe(0);
    expect(same.out).toContain("# Real page");
  });

  test("--redirects=any follows everywhere, none follows nothing, bad values are usage errors", async () => {
    const any = await bin(["html2md", "--url", `${base}/away`, "--redirects=any"]);
    expect(any.code).toBe(0);
    expect(any.out).toContain("# Real page");
    const none = await bin(["html2md", "--url", `${base}/same`, "--redirects", "none"]);
    expect(none.code).toBe(1);
    expect(none.err).toContain("redirects are off");
    expect((await bin(["html2md", "--url", `${base}/ok`, "--redirects=sideways"])).code).toBe(2);
  });

  test("a redirect loop stops", async () => {
    const r = await bin(["html2md", "--url", `${base}/loop`]);
    expect(r.code).toBe(1);
    expect(r.err).toContain("more than 10 redirects");
  });

  test("md view --url fails the same way before it needs a terminal, and caches good pages", async () => {
    const gone = await bin(["md", "view", "--url", `${base}/gone`]);
    expect(gone.code).toBe(1);
    expect(gone.err).toBe(`opentui-nvim: could not fetch ${base}/gone: HTTP 404 Not Found\n`);
    const away = await bin(["md", "view", "--url", `${base}/away`]);
    expect(away.code).toBe(1);
    expect(away.err).toContain("another host");
    const cache = mkdtempSync(join(tmpdir(), "otn-cache-"));
    try {
      const ok = await bin(["md", "view", "--url", `${base}/ok`, "--cache", cache]);
      expect(ok.err).toContain("needs a terminal"); // fetched fine, then no tty
      expect(readdirSync(cache)).toHaveLength(1);
      await bin(["md", "view", "--url", `${base}/gone`, "--cache", cache]);
      expect(readdirSync(cache)).toHaveLength(1); // a failed fetch caches nothing
    } finally {
      rmSync(cache, { recursive: true, force: true });
    }
  });
});
