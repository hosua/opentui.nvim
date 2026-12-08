// mdream through its WASM build. The default entry loads a native .node addon with
// createRequire, which `bun build --compile` cannot see, so the compiled binary would die
// with "Cannot find native binding". The WASM file is embedded as an asset instead and
// initialised synchronously on first use: instantiating it costs ~7 MiB of anonymous memory, so a
// window that never converts HTML (every `host` and `app` process) must not pay for it.
import { readFileSync } from "node:fs";
import * as wasm from "mdream/wasm";
import wasmFile from "mdream/wasm/mdream_edge_bg.wasm" with { type: "file" };

let ready = false;
function init(): void {
  if (ready) return;
  ready = true;
  wasm.initSync({ module: readFileSync(wasmFile) });
}

export const htmlToMarkdown: typeof wasm.htmlToMarkdown = (...a) => {
  init();
  return wasm.htmlToMarkdown(...a);
};
export const htmlToMarkdownBytes: typeof wasm.htmlToMarkdownBytes = (...a) => {
  init();
  return wasm.htmlToMarkdownBytes(...a);
};
export const htmlToMarkdownResult: typeof wasm.htmlToMarkdownResult = (...a) => {
  init();
  return wasm.htmlToMarkdownResult(...a);
};
export class MarkdownStream extends wasm.MarkdownStream {
  constructor(...a: ConstructorParameters<typeof wasm.MarkdownStream>) {
    init();
    super(...a);
  }
}
