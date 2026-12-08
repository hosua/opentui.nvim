// Compiles src/main.tsx into ../bin/opentui-nvim. The libc is fixed at build time so Bun
// embeds only the matching OpenTUI native package (see opentui.com standalone-executables).
//
// Memory and startup (measured, docs/memory.md): the default build is minified (whitespace and
// syntax, names kept so a stack trace stays readable) and carries JavaScriptCore bytecode, which
// takes a window from ~180 ms to ~55 ms to its first frame and saves ~7 MiB per process.
//   OPENTUI_NVIM_SLIM=1    leave out Solid, three.js, WebGPU, QR codes and SSH (see src/modules.ts)
//   OPENTUI_NVIM_DEBUG=1   no minify, no bytecode: readable source in the binary for debugging
//   OPENTUI_NVIM_OUT=path  where to write the binary (default ../bin/opentui-nvim)
import { mkdirSync } from "node:fs";
import { dirname } from "node:path";

const libc = process.env.OPENTUI_NVIM_LIBC === "musl" ? "musl" : "glibc";
const debug = process.env.OPENTUI_NVIM_DEBUG === "1";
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
    "process.env.OPENTUI_LIBC": JSON.stringify(libc),
    "process.env.OPENTUI_NVIM_SLIM": JSON.stringify(process.env.OPENTUI_NVIM_SLIM === "1" ? "1" : "0"),
  },
});
if (!result.success) {
  for (const log of result.logs) console.error(String(log));
  process.exit(1);
}
console.log(`built ${outfile} (${libc}${debug ? ", debug" : ""}${process.env.OPENTUI_NVIM_SLIM === "1" ? ", slim" : ""})`);
