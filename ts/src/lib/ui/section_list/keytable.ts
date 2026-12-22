// The one key table of a SectionList: it binds the keys (model.ts looks them up here) and it
// is the legend (the window publishes exactly these entries). Nothing is bound that is not
// listed, and nothing is listed that is not bound: test/section_list.test.ts checks both.
import { fromNvimKey, keyLabel } from "../../keys.ts";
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
  "home",
  "end",
  "pageup",
  "pagedown",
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

/** Did the spec hand the core's own key `k` (`p`, `g`) to the plugin? */
export const freed = (spec: { free_keys?: readonly string[] }, k: string): boolean => spec.free_keys?.includes(k) === true;

/** The fold keys: `tab/za`, or `za` alone once the spec handed ⇥ to the plugin (`free_keys = { "<Tab>" }`). */
export const foldBind = (spec: { free_keys?: readonly string[] }): Bind =>
  freed(spec, "<Tab>")
    ? { label: "za", desc: "fold", priority: 4, keys: { za: "fold" } }
    : { label: "tab/za", desc: "fold", priority: 4, keys: { tab: "fold", za: "fold" } };

export interface Bind {
  /** Legend key text before icons: `j/k`, `enter`, `tab/za`. */
  label: string;
  desc: string;
  /** Higher drops first when the legend does not fit; 0 never drops. */
  priority: number;
  /** Key name (as keys.ts names them, `za` for the two-key chords) -> internal action. */
  keys: Record<string, string>;
  danger?: boolean;
  /** Bound but not listed: the key works (⏎ folds a header) and the legend leaves it out. */
  hidden?: boolean;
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

const labelOf = keyLabel;

/** What the keys do right now. `hasQuery` adds the keys that only matter after a search. */
export function bindings(
  spec: {
    multi?: boolean;
    search?: boolean;
    /** `filter`: `/` narrows the list; there is no n/N and the words say filter. */
    search_mode?: "filter";
    free_keys?: string[];
    esc?: "close";
    keys?: KeySpec[];
    /** What ⏎ on a row does, in the legend (`load`); default `select`. */
    select_desc?: string;
    /** False when Lua has no `on_select`: ⏎ on a row does nothing, so the legend does not list it. */
    has_on_select?: boolean;
  },
  hasQuery: boolean,
  ranging = false,
  onRow = true,
): Bindings {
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
        pagedown: "header-next",
        pageup: "header-prev",
        "S-down": "header-next",
        "S-up": "header-prev",
      },
    },
  ];
  // ⏎ folds a header and selects a row. With no on_select (and no description of its own) the row
  // half does nothing, and a key that does nothing is not in the legend (rule 07).
  if (spec.has_on_select !== false || spec.select_desc)
    binds.push({ label: "enter", desc: spec.select_desc ?? "select", priority: 1, keys: { return: "nav" } });
  else binds.push({ label: "", desc: "", priority: 0, keys: { return: "nav" }, hidden: true });
  if (spec.multi && ranging) {
    binds.push({ label: "space/V", desc: "mark range", priority: 1, keys: { space: "mark", V: "range" } });
    binds.push({ label: "esc", desc: "cancel range", priority: 1, keys: {} });
  } else if (spec.multi) {
    binds.push({ label: "space", desc: "mark", priority: 1, keys: { space: "mark" } });
    if (!(spec.keys ?? []).some((k) => k.key === "V"))
      binds.push({ label: "V", desc: "range", priority: 6, keys: { V: "range" }, hidden: !onRow });
  }
  const filter = spec.search === true && spec.search_mode === "filter";
  if (spec.search) binds.push({ label: "/", desc: filter ? "filter" : "search", priority: 2, keys: { "/": "nav" } });
  if (spec.search && hasQuery) {
    if (!filter) binds.push({ label: "n/N", desc: "next match", priority: 2, keys: { n: "nav", N: "nav" } });
    binds.push({ label: "esc", desc: filter ? "clear filter" : "clear search", priority: 2, keys: { escape: "clear" } });
  }
  binds.push({ label: "l/h", desc: "open/close", priority: 4, keys: { l: "open", h: "close" } });
  binds.push(foldBind(spec));
  binds.push({ label: "zR/zM", desc: "all", priority: 5, keys: { zR: "open-all", zM: "close-all" } });
  binds.push(
    freed(spec, "g")
      ? { label: "G/Home/End", desc: "ends", priority: 5, keys: { G: "nav", home: "nav", end: "nav" } }
      : { label: "gg/G/Home/End", desc: "ends", priority: 5, keys: { g: "nav", G: "nav", home: "nav", end: "nav" } },
  );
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
  binds.push(quitBind(spec.esc === "close" && !hasQuery && !ranging));
  const keys: Record<string, string> = {};
  for (const b of binds) Object.assign(keys, b.keys);
  // Esc first ends a range that is being drawn
  if (spec.multi && ranging) keys.escape = "range-cancel";
  return { binds, keys };
}

/** The legend of the normal mode, one entry per bind, `q close` last. */
export const legendOf = (b: Bindings): PriorityItem[] =>
  b.binds.filter((x) => !x.hidden).map((x) => ({ key: x.label, desc: x.desc, priority: x.priority }));

/** The legend while the `/` prompt is open. */
export const SEARCH_LEGEND: PriorityItem[] = [
  { key: "type", desc: "query", priority: 2 },
  { key: "enter", desc: "search", priority: 1 },
  { key: "esc", desc: "cancel", priority: 0 },
];

/** The legend while the `/` prompt of a filter list is open: the list follows what is typed. */
export const FILTER_LEGEND: PriorityItem[] = [
  { key: "type", desc: "filter", priority: 2 },
  { key: "up/down", desc: "move", priority: 2 },
  { key: "enter", desc: "keep", priority: 1 },
  { key: "esc", desc: "cancel", priority: 0 },
];

/** The legend of a list now: the prompt's, or the key table's. */
export function listLegend(
  spec: Parameters<typeof bindings>[0],
  nav: { searching: boolean; query: string },
  ranging = false,
  onRow = true,
): PriorityItem[] {
  if (nav.searching) return spec.search === true && spec.search_mode === "filter" ? FILTER_LEGEND : SEARCH_LEGEND;
  return legendOf(bindings(spec, nav.query !== "", ranging, onRow));
}
