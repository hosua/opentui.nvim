// Compiles src/main.tsx into ../bin/opentui-nvim. The libc is fixed at build time so Bun
// embeds only the matching OpenTUI native package (see opentui.com standalone-executables).
import { mkdirSync } from "node:fs";

const libc = process.env.OPENTUI_NVIM_LIBC === "musl" ? "musl" : "glibc";
mkdirSync("../bin", { recursive: true });
const result = await Bun.build({
  entrypoints: ["./src/main.tsx"],
  compile: { outfile: "../bin/opentui-nvim" },
  define: { "process.env.OPENTUI_LIBC": JSON.stringify(libc) },
  minify: false,
});
if (!result.success) {
  for (const log of result.logs) console.error(String(log));
  process.exit(1);
}
console.log(`built bin/opentui-nvim (${libc})`);
