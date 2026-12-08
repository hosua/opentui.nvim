// Garbage collection for a window that is being used. JavaScriptCore starts a collection when the
// JS heap grew, and a redraw makes little JS heap (11 MiB, flat) but a lot of native memory that
// dies with its JS owner (strings, error stacks, renderable props). Under constant input that
// garbage piles up to 30-60 MiB before the collector runs by itself, and the window's RSS swings
// between ~100 and ~165 MiB. `Bun.gc(false)` did not help (measured: same peaks); a full collection
// costs ~5 ms on this heap, so it runs only when the RSS grew by `GROW` since the last one, checked
// once a second. An idle window never reaches the threshold, so it costs nothing.
const GROW = 12 * 1024 * 1024;
const EVERY_MS = 1000;

export function installGcPacer(o: { grow?: number; everyMs?: number; rss?: () => number; gc?: () => void } = {}): () => void {
  const grow = o.grow ?? GROW;
  const rss = o.rss ?? (() => process.memoryUsage().rss);
  const gc = o.gc ?? (() => void Bun.gc(true));
  let floor = rss();
  const timer = setInterval(() => {
    const now = rss();
    if (now - floor < grow) return;
    gc();
    floor = rss();
  }, o.everyMs ?? EVERY_MS);
  timer.unref();
  return () => clearInterval(timer);
}
