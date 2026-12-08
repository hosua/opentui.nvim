// Imported first by main.tsx, before React is loaded.
//
// The compiled binary carries React's development build. In development React reports every
// component render, update and commit as a `performance.measure` entry (plus a `console.timeStamp`
// call) for the browser's performance tracks. Nobody reads them here, and Bun keeps every entry in
// the process's timeline forever: ~40 entries with a `detail` object per key press, which is
// ~35 KiB of native memory per press (a window under constant `j`/`k` grew 10-13 MiB a minute).
//
// React decides once, when `react-reconciler` is first evaluated, whether `console.timeStamp` and
// `performance.measure` exist (`supportsUserTiming`). Taking `console.timeStamp` away turns the whole
// feature off, and nothing else of ours uses it. See docs/memory.md ("A window under input").
const c = console as { timeStamp?: unknown };
if (typeof c.timeStamp === "function") c.timeStamp = undefined;
