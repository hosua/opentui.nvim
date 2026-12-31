// Compiles src/main.tsx into ../bin/opentui-nvim. The libc is fixed at build time so Bun
// embeds only the matching OpenTUI native package (see opentui.com standalone-executables).
//
// Memory and startup (measured, docs/memory.md): the default build is minified (whitespace and
// syntax, names kept so a stack trace stays readable) and carries JavaScriptCore bytecode, which
// takes a window from ~180 ms to ~55 ms to its first frame and saves ~7 MiB per process.
// The default build is slim: no Solid, three.js, WebGPU, QR codes or SSH (see src/modules.ts; no owned
// plugin imports them, ~9 MiB less per window).
//   OPENTUI_NVIM_FULL=1    bundle them too (the whole OpenTUI API index)
//   OPENTUI_NVIM_DEBUG=1   no minify, no bytecode: readable source in the binary for debugging
//   OPENTUI_NVIM_OUT=path  where to write the binary (default ../bin/opentui-nvim)
import { mkdirSync } from "node:fs";
import { dirname } from "node:path";

const libc = process.env.OPENTUI_NVIM_LIBC === "musl" ? "musl" : "glibc";
const debug = process.env.OPENTUI_NVIM_DEBUG === "1";
const slim = process.env.OPENTUI_NVIM_FULL !== "1";
const outfile = process.env.OPENTUI_NVIM_OUT ?? "../bin/opentui-nvim";
mkdirSync(dirname(outfile), { recursive: true });
const result = await Bun.build({
  entrypoints: ["./src/main.tsx"],
  compile: { outfile },
  // ESM, because the entry awaits at the top level and bytecode needs a compiled ESM entry
  format: "esm",
  minify: debug ? false : { whitespace: true, syntax: true, identifiers: false },
  bytecode: !debug,
  define: {
    // Since Bun 1.5 a minified build picks React's production files, which have neither the `jsxDEV` a plugin app's
    // tsx is compiled to nor the `act` the scripted host waits with: every app window died at start.
    "process.env.NODE_ENV": '"development"',
    "process.env.OPENTUI_LIBC": JSON.stringify(libc),
    "process.env.OPENTUI_NVIM_FULL": JSON.stringify(slim ? "0" : "1"),
  },
});
if (!result.success) {
  for (const log of result.logs) console.error(String(log));
  process.exit(1);
}
console.log(`built ${outfile} (${libc}${debug ? ", debug" : ""}${slim ? ", slim" : ", full"})`);
