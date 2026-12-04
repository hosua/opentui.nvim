// The one key table of a SectionList: it binds the keys (model.ts looks them up here) and it
// is the legend (the window publishes exactly these entries). Nothing is bound that is not
// listed, and nothing is listed that is not bound: test/section_list.test.ts checks both.
import { fromNvimKey } from "../../keys.ts";
import type { PriorityItem } from "../../legend.ts";

export interface KeySpec {
  /** Neovim notation: `x`, `<Space>`, `<C-x>`. */
  key: string;
  desc: string;
  action: string;
  priority?: number;
  danger?: boolean;
}

/** Keys the window owns. A plugin key on one of these is rejected by Lua before anything opens. */
export const RESERVED = [
  "j",
  "k",
  "J",
  "K",
  "l",
  "h",
  "g",
  "G",
  "z",
  "/",
  "n",
  "N",
  "q",
  "<CR>",
  "<Tab>",
  "<Esc>",
  "<C-d>",
  "<C-u>",
  "<Down>",
  "<Up>",
];

export interface Bind {
  /** Legend key text before icons: `j/k`, `enter`, `tab/za`. */
  label: string;
  desc: string;
  /** Higher drops first when the legend does not fit; 0 never drops. */
  priority: number;
  /** Key name (as keys.ts names them, `za` for the two-key chords) -> internal action. */
  keys: Record<string, string>;
  danger?: boolean;
}

export interface Bindings {
  binds: Bind[];
  /** Flat lookup of every key that is bound, aliases included. */
  keys: Record<string, string>;
}

/** `q close`, or `q/Esc close` for a transient picker (`esc = "close"`) while no search is active (then Esc clears it). */
export const quitBind = (withEsc: boolean): Bind =>
  withEsc
    ? { label: "q/Esc", desc: "close", priority: 0, keys: { q: "nav", escape: "esc-close" } }
    : { label: "q", desc: "close", priority: 0, keys: { q: "nav" } };

const labelOf = (nvimKey: string): string => {
  const name = fromNvimKey(nvimKey) ?? nvimKey;
  if (name.startsWith("C-")) return `<${name}>`;
  return name === "return" ? "enter" : name === "escape" ? "esc" : name;
};

/** What the keys do right now. `hasQuery` adds the keys that only matter after a search. */
export function bindings(spec: { multi?: boolean; search?: boolean; esc?: "close"; keys?: KeySpec[] }, hasQuery: boolean): Bindings {
  const binds: Bind[] = [
    { label: "j/k", desc: "move", priority: 2, keys: { j: "nav", k: "nav", down: "nav", up: "nav" } },
    {
      label: "J/K",
      desc: "header",
      priority: 3,
      keys: {
        J: "header-next",
        K: "header-prev",
        "C-d": "header-next",
        "C-u": "header-prev",
        "S-down": "header-next",
        "S-up": "header-prev",
      },
    },
    { label: "enter", desc: "select", priority: 1, keys: { return: "nav" } },
  ];
  if (spec.multi) binds.push({ label: "space", desc: "mark", priority: 1, keys: { space: "mark" } });
  if (spec.search) binds.push({ label: "/", desc: "search", priority: 2, keys: { "/": "nav" } });
  if (spec.search && hasQuery) {
    binds.push({ label: "n/N", desc: "next match", priority: 2, keys: { n: "nav", N: "nav" } });
    binds.push({ label: "esc", desc: "clear search", priority: 2, keys: { escape: "clear" } });
  }
  binds.push({ label: "l/h", desc: "open/close", priority: 4, keys: { l: "open", h: "close" } });
  binds.push({ label: "tab/za", desc: "fold", priority: 4, keys: { tab: "fold", za: "fold" } });
  binds.push({ label: "zR/zM", desc: "all", priority: 5, keys: { zR: "open-all", zM: "close-all" } });
  binds.push({ label: "gg/G", desc: "ends", priority: 5, keys: { g: "nav", G: "nav" } });
  for (const k of spec.keys ?? []) {
    const name = fromNvimKey(k.key);
    if (name)
      binds.push({
        label: labelOf(k.key),
        desc: k.desc,
        priority: k.priority ?? 1,
        keys: { [name]: `user:${k.action}` },
        danger: k.danger,
      });
  }
  binds.push(quitBind(spec.esc === "close" && !hasQuery));
  const keys: Record<string, string> = {};
  for (const b of binds) Object.assign(keys, b.keys);
  return { binds, keys };
}

/** The legend of the normal mode, one entry per bind, `q close` last. */
export const legendOf = (b: Bindings): PriorityItem[] => b.binds.map((x) => ({ key: x.label, desc: x.desc, priority: x.priority }));

/** The legend while the `/` prompt is open. */
export const SEARCH_LEGEND: PriorityItem[] = [
  { key: "type", desc: "query", priority: 2 },
  { key: "enter", desc: "search", priority: 1 },
  { key: "esc", desc: "cancel", priority: 0 },
];
