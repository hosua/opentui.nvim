// Theme tokens: the colours a window is drawn with, resolved from Neovim's highlight groups by
// lua/opentui/theme.lua and sent in `mount` and `theme` messages. Outside Neovim the built-in
// dark palette (colors.ts) is used; `--theme=<file.json>` pins tokens, which is also how frame
// tests fix their colours. Plugin code never writes a hex value: it asks for a token.
import { readFileSync } from "node:fs";
import { createContext, createElement, type ReactNode, useContext } from "react";
import * as c from "./colors.ts";
import type { ThemeMessage } from "./protocol.ts";

export const TOKEN_NAMES = [
  "bg",
  "fg",
  "border",
  "select_bg",
  "select_fg",
  "dim",
  "title",
  "section",
  "key",
  "desc",
  "label",
  "mode",
  "bullet",
  "match",
  "danger",
  "warn",
  "ok",
  "info",
  "add",
  "remove",
  "change",
  "hunk",
] as const;
export type TokenName = (typeof TOKEN_NAMES)[number];
export type Tokens = Record<TokenName, string>;

export interface Theme {
  /** Every token as `#rrggbb`. With `transparent`, `bg` is only the colour contrast was judged against. */
  tokens: Tokens;
  /** True when the editor background is NONE: draw no background fill. */
  transparent: boolean;
  truecolor: boolean;
  /** WCAG contrast a meaning colour needs on the selection band, else it is drawn in `select_fg`. */
  minContrast: number;
}

/** The dark palette, built from the named colours. Used outside Neovim and for missing tokens. */
export const DEFAULT_TOKENS: Tokens = {
  bg: c.slate900,
  fg: c.slate100,
  border: c.blue400,
  select_bg: c.cursorBg,
  select_fg: c.slate100,
  dim: c.slate500,
  title: c.slate100,
  section: c.amber400,
  key: c.cyan400,
  desc: c.slate400,
  label: c.slate100,
  mode: c.orange400,
  bullet: c.cyan400,
  match: c.cyan400,
  danger: c.red400,
  warn: c.amber400,
  ok: c.green400,
  info: c.blue400,
  add: c.green400,
  remove: c.red400,
  change: c.amber400,
  hunk: c.blue400,
};

export const DEFAULT_THEME: Theme = { tokens: DEFAULT_TOKENS, transparent: false, truecolor: true, minContrast: 4.5 };

/** Merge a (possibly partial) token map over the defaults; unknown names are ignored. */
export function makeTheme(
  tokens: Record<string, string> | undefined,
  o: { transparent?: boolean; truecolor?: boolean; minContrast?: number } = {},
): Theme {
  const out = { ...DEFAULT_TOKENS };
  for (const name of TOKEN_NAMES) {
    const v = tokens?.[name];
    if (typeof v === "string" && /^#[0-9a-f]{6}$/i.test(v)) out[name] = v;
  }
  return { tokens: out, transparent: o.transparent ?? false, truecolor: o.truecolor ?? true, minContrast: o.minContrast ?? 4.5 };
}

export const themeFromMessage = (m: ThemeMessage): Theme =>
  makeTheme(m.tokens, { transparent: m.transparent, truecolor: m.truecolor, minContrast: m.min_contrast });

/** A token file: `{ "tokens": {...}, "transparent": false, "truecolor": true }` or just the token map. */
export function loadThemeFile(path: string): Theme {
  const data = JSON.parse(readFileSync(path, "utf8")) as Record<string, unknown>;
  const tokens = (data.tokens && typeof data.tokens === "object" ? data.tokens : data) as Record<string, string>;
  return makeTheme(tokens, { transparent: data.transparent === true, truecolor: data.truecolor !== false });
}

const lin = (v: number) => (v <= 0.03928 ? v / 12.92 : ((v + 0.055) / 1.055) ** 2.4);
const luminance = (hex: string) => {
  const n = Number.parseInt(hex.slice(1), 16);
  return 0.2126 * lin(((n >> 16) & 255) / 255) + 0.7152 * lin(((n >> 8) & 255) / 255) + 0.0722 * lin((n & 255) / 255);
};
/** WCAG contrast ratio of two `#rrggbb` colours, 1 to 21. */
export function contrast(a: string, b: string): number {
  const [hi, lo] = [luminance(a), luminance(b)].sort((x, y) => y - x) as [number, number];
  return (hi + 0.05) / (lo + 0.05);
}

/** `a` moved `t` (0 to 1) of the way toward `b`, both `#rrggbb`. */
export function mix(a: string, b: string, t: number): string {
  const n = (hex: string) => Number.parseInt(hex.slice(1), 16);
  const [x, y] = [n(a), n(b)];
  const ch = (shift: number) => Math.round(((x >> shift) & 255) + (((y >> shift) & 255) - ((x >> shift) & 255)) * t);
  return `#${[16, 8, 0].map((sh) => ch(sh).toString(16).padStart(2, "0")).join("")}`;
}

/**
 * `fg` where it reads on `on` at `min`; else the nearest colour on the way to the theme's text that does
 * (keeps some of the hue), else whichever of text, page, black, white reads best. Pure.
 */
export function readable(fg: string, on: string, k: Tokens, min = 4.5): string {
  if (contrast(fg, on) >= min) return fg;
  for (let i = 1; i <= 10; i++) {
    const c = mix(fg, k.fg, i / 10);
    if (contrast(c, on) >= min) return c;
  }
  return [k.fg, k.bg, "#000000", "#ffffff"].sort((a, b) => contrast(b, on) - contrast(a, on))[0] as string;
}

/** The colour search matches are drawn in on `on` (default the page): the `match` token when it reads there. */
export function matchColor(theme: Theme, on: string = theme.tokens.bg): string {
  return readable(theme.tokens.match, on, theme.tokens, theme.minContrast);
}

/** The text colour for cells drawn ON the `match` colour as a background: the theme's text or page, whichever reads. */
export function onMatch(theme: Theme): string {
  const k = theme.tokens;
  return [k.fg, k.bg, "#000000", "#ffffff"].sort((a, b) => contrast(b, k.match) - contrast(a, k.match))[0] as string;
}

/** A token's colour, or a meaning name (`danger`, `warn`, `ok`, `info`, a row `hl`) resolved to a token. */
export function tokenColor(theme: Theme, name: string | undefined, fallback: TokenName = "label"): string {
  if (name && (TOKEN_NAMES as readonly string[]).includes(name)) return theme.tokens[name as TokenName];
  return theme.tokens[fallback];
}

const Ctx = createContext<Theme>(DEFAULT_THEME);

export function ThemeProvider({ theme, children }: { theme: Theme; children?: ReactNode }) {
  return createElement(Ctx.Provider, { value: theme }, children);
}

/** The current tokens; the component re-renders when Lua pushes a new theme. */
export const useTheme = (): Theme => useContext(Ctx);
