// A window under constant input must not grow. The compiled binary carries React's development
// build, which reports every component render as a `performance.measure` entry that Bun keeps for
// ever: ~35 KiB of native memory per key press, 10-13 MiB a minute for a window on `j`/`k`. The JS
// heap stays flat, so only the process's own memory shows it. This runs the real binary in a
// terminal of its own (a host list and an app), presses keys, and compares the anonymous memory
// (`OPENTUI_NVIM_MEMLOG`, SIGUSR2: after a full GC) before and after a few thousand more.
import { afterAll, beforeAll, describe, expect, test } from "bun:test";
import { existsSync, mkdtempSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";

const BIN = join(import.meta.dir, "../../bin/opentui-nvim");
const FIX = join(import.meta.dir, "fixtures");
const MIB = 1024 * 1024;
/** Presses between the two readings. Unfixed: +35 KiB each, so ~+60 MiB; fixed: about +1 MiB. */
const KEYS = 1200;
const WARMUP = 400;
const PRESS_MS = 6;
/** What the readings may differ by. Unfixed code is five times over. */
const BUDGET = 12 * MIB;

let dir: string;
beforeAll(() => {
  if (!existsSync(BIN)) throw new Error(`${BIN} is missing: run \`make build\` first`);
  dir = mkdtempSync(join(tmpdir(), "otn-growth-"));
});
afterAll(() => rmSync(dir, { recursive: true, force: true }));

/** Anonymous bytes of the process after a full GC (the memlog report). */
async function anon(p: { pid: number; kill(s: string): void }, log: string): Promise<number> {
  const before = existsSync(log) ? (await Bun.file(log).text()).split("\n").filter(Boolean).length : 0;
  p.kill("SIGUSR2");
  for (let i = 0; i < 200; i++) {
    await Bun.sleep(50);
    const lines = existsSync(log) ? (await Bun.file(log).text()).split("\n").filter(Boolean) : [];
    if (lines.length > before)
      return (JSON.parse(lines[lines.length - 1] as string) as { smaps: { Anonymous: number } }).smaps.Anonymous * 1024;
  }
  throw new Error("no memory report after SIGUSR2");
}

async function measure(name: string, args: string[]): Promise<{ first: number; last: number }> {
  const log = join(dir, `${name}.jsonl`);
  let out = 0;
  const p = Bun.spawn([BIN, ...args], {
    env: { ...process.env, OPENTUI_NVIM_MEMLOG: log, COLORTERM: "truecolor" },
    stdout: "ignore",
    stderr: "ignore",
    // the child blocks when nobody reads its terminal
    terminal: {
      cols: 120,
      rows: 40,
      data(_t: unknown, d: Uint8Array) {
        out += d.length;
      },
    },
  } as never) as unknown as { pid: number; kill(s: string): void; exited: Promise<number>; terminal: { write(s: string): void } };
  try {
    for (let i = 0; i < 200 && out === 0; i++) await Bun.sleep(25);
    expect(out).toBeGreaterThan(0);
    const press = async (n: number) => {
      for (let i = 0; i < n; i++) {
        p.terminal.write(i % 2 === 0 ? "j" : "k");
        // one press per event-loop turn: presses that arrive together are one render
        await Bun.sleep(PRESS_MS);
      }
      await Bun.sleep(300);
    };
    await press(WARMUP);
    const first = await anon(p, log);
    await press(KEYS);
    return { first, last: await anon(p, log) };
  } finally {
    p.kill("SIGKILL");
    await p.exited;
  }
}

describe("a window under input does not grow", () => {
  test("host list: j/k on 200 rows", async () => {
    const r = await measure("host", ["host", `--spec=${join(FIX, "growth_list.json")}`]);
    console.log(`host list: ${(r.first / MIB).toFixed(1)} -> ${(r.last / MIB).toFixed(1)} MiB anonymous after ${KEYS} more keys`);
    expect(r.last - r.first).toBeLessThan(BUDGET);
  }, 60_000);

  test("app: j/k redraws every row through function components", async () => {
    const r = await measure("app", ["app", join(FIX, "growth_app.tsx")]);
    console.log(`app: ${(r.first / MIB).toFixed(1)} -> ${(r.last / MIB).toFixed(1)} MiB anonymous after ${KEYS} more keys`);
    expect(r.last - r.first).toBeLessThan(BUDGET);
  }, 60_000);
});
