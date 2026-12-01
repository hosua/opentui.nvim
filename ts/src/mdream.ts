// mdream through its WASM build. The default entry loads a native .node addon with
// createRequire, which `bun build --compile` cannot see, so the compiled binary would die
// with "Cannot find native binding". The WASM file is embedded as an asset instead and
// initialised synchronously here; the API is the same.
import { readFileSync } from "node:fs";
import { initSync } from "mdream/wasm";
import wasmFile from "mdream/wasm/mdream_edge_bg.wasm" with { type: "file" };

initSync({ module: readFileSync(wasmFile) });

export { htmlToMarkdown, htmlToMarkdownBytes, htmlToMarkdownResult, MarkdownStream } from "mdream/wasm";
