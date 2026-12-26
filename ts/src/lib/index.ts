// The shared library, importable by plugin apps as "opentui-nvim". Subpaths
// ("opentui-nvim/colors", "opentui-nvim/ui", ...) expose one module each.
export * from "./app.tsx";
export * from "./colors.ts";
export * from "./fuzzy.ts";
export * from "./history.ts";
export * from "./keys.ts";
export * from "./layout.ts";
export * from "./legend.ts";
export * from "./md_links.ts";
export * from "./mdreader.tsx";
export * from "./mdview.tsx";
export * from "./nav.ts";
export * from "./options.ts";
export * from "./palette.ts";
export * from "./protocol.ts";
export * from "./rows.ts";
export * from "./rpc.ts";
export * from "./settings.ts";
export * from "./theme.ts";
export * from "./tree.tsx";
export * from "./truecolor.ts";
export { Widget, type WidgetProps } from "./ui/Widget.tsx";
export * from "./ui.tsx";
