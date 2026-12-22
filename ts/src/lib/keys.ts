// OpenTUI KeyEvent -> the key names state.ts understands: "j", "J", "/", "<",
// "space", "return", "escape", "C-d", "S-tab". Printable keys are named by the
// character they type, so shifted keys and non-US layouts need no table.
export interface KeyLike {
  name: string;
  sequence: string;
  ctrl?: boolean;
  meta?: boolean;
  shift?: boolean;
}

const NAMED = new Set([
  "return",
  "escape",
  "tab",
  "backspace",
  "up",
  "down",
  "left",
  "right",
  "pageup",
  "pagedown",
  "home",
  "end",
  "delete",
  "space",
]);

export function keyName(e: KeyLike): string | null {
  if (e.ctrl) return e.name ? `C-${e.name}` : null;
  if (e.meta) {
    // Alt: a letter keeps its case (Alt+Shift+x is `A-X`), a named key is `A-return`, `A-tab` …
    if ([...e.name].length === 1) return `A-${e.shift ? e.name.toUpperCase() : e.name}`;
    if (e.name === "enter") return "A-return";
    return NAMED.has(e.name) && e.name !== "escape" ? `A-${e.name}` : null;
  }
  if (e.name === "enter") return "return";
  if (e.name === "tab" && e.shift) return "S-tab";
  if (e.shift && (e.name === "up" || e.name === "down")) return `S-${e.name}`;
  if (e.name === "space" || e.sequence === " ") return "space";
  if (NAMED.has(e.name)) return e.name;
  if ([...e.sequence].length === 1 && e.sequence >= " ") return e.sequence;
  return null;
}

const NVIM_NAMES: Record<string, string> = {
  cr: "return",
  enter: "return",
  return: "return",
  esc: "escape",
  space: "space",
  tab: "tab",
  bs: "backspace",
  up: "up",
  down: "down",
  left: "left",
  right: "right",
  "s-tab": "S-tab",
  "s-down": "S-down",
  "s-up": "S-up",
  pageup: "pageup",
  pagedown: "pagedown",
  home: "home",
  end: "end",
};

/** Neovim key notation (`<Space>`, `<C-x>`, `<CR>`, `x`) as the names `keyName` produces; null when unsupported. */
export function fromNvimKey(key: string): string | null {
  const m = /^<(.+)>$/.exec(key);
  if (!m) return [...key].length === 1 && key > " " ? key : null;
  const inner = m[1] as string;
  const ctrl = /^[Cc]-(.)$/.exec(inner);
  if (ctrl) return `C-${(ctrl[1] as string).toLowerCase()}`;
  const alt = /^[AaMm]-(.+)$/.exec(inner);
  if (alt) {
    const rest = alt[1] as string;
    if ([...rest].length === 1) return rest > " " ? `A-${rest}` : null;
    const named = NVIM_NAMES[rest.toLowerCase()];
    return named && named !== "escape" ? `A-${named}` : null;
  }
  return NVIM_NAMES[inner.toLowerCase()] ?? null;
}

const ALT_ICONS: Record<string, string> = { return: "⏎", space: "␣", tab: "⇥", backspace: "⌫", up: "↑", down: "↓", left: "←", right: "→" };

/** A plugin key as its legend entry reads before icons are applied: `<C-d>`, `A-x`, `enter`, `esc`, `x`. */
export function keyLabel(nvimKey: string): string {
  const name = fromNvimKey(nvimKey) ?? nvimKey;
  if (name.startsWith("C-")) return `<${name}>`;
  if (name.startsWith("A-")) {
    const rest = name.slice(2);
    return `A-${ALT_ICONS[rest] ?? rest}`;
  }
  return name === "return" ? "enter" : name === "escape" ? "esc" : name;
}
