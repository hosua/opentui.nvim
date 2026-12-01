// Headless plugin app for the binary test: imports from every package family through the
// host and prints what it saw as JSON. Lives next to no node_modules when it runs.
import { RGBA } from "@opentui/core";
import { KeymapProvider } from "@opentui/keymap/react";
import { useKeyboard } from "@opentui/react";
import { QRCodeRenderable } from "@opentui/qrcode";
import { htmlToMarkdown } from "mdream";
import { blue400, navKey, initNav } from "opentui-nvim";
import { Line } from "opentui-nvim/ui";
import { createSignal } from "solid-js";
import { Scene } from "three";

const el = <box />;
console.log(
  JSON.stringify({
    argv: process.argv.slice(2),
    color: blue400,
    rgba: typeof RGBA.fromHex,
    keymap: typeof KeymapProvider,
    react: typeof useKeyboard,
    qr: typeof QRCodeRenderable,
    md: htmlToMarkdown("<h1>x</h1>").trim(),
    nav: navKey(initNav(), "j", { total: 5, page: 5, matches: () => [] }).nav.cursor,
    line: typeof Line,
    solid: typeof createSignal,
    three: typeof Scene,
    jsx: typeof el,
  }),
);
