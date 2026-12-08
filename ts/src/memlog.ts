// Debug aid for memory work: with OPENTUI_NVIM_MEMLOG=<file>, SIGUSR2 appends one JSON line to
// <file> with the process's memory (process.memoryUsage, JavaScriptCore's heap stats and
// /proc/self/smaps_rollup). Off unless the variable is set; costs nothing then.
import { appendFileSync, readFileSync } from "node:fs";

function rollup(): Record<string, number> {
  const out: Record<string, number> = {};
  try {
    for (const line of readFileSync("/proc/self/smaps_rollup", "utf8").split("\n")) {
      const m = /^(\w+):\s+(\d+) kB/.exec(line);
      if (m) out[m[1] as string] = Number(m[2]);
    }
  } catch {
    /* not Linux */
  }
  return out;
}

export function installMemlog(file: string | undefined = process.env.OPENTUI_NVIM_MEMLOG): void {
  if (!file) return;
  process.on("SIGUSR2", () => {
    void (async () => {
      let heap: unknown = null;
      try {
        const jsc = await import("bun:jsc");
        Bun.gc(true);
        heap = { stats: jsc.heapStats(), size: jsc.heapSize?.() };
      } catch {
        /* not Bun */
      }
      const line = { t: Date.now(), argv: process.argv.slice(2, 3), mem: process.memoryUsage(), smaps: rollup(), heap };
      appendFileSync(file, `${JSON.stringify(line)}\n`);
    })();
  });
}
