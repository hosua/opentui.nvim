// The markdown viewer (`md view`, and `MdView` for plugin apps): a vim-like page. OpenTUI's Markdown component draws
// the document (tree-sitter highlights the fenced code); the keys come from lib/nav.ts so
// they match every other opentui-nvim app.
import {
  type MarkdownBlock,
  type MarkdownInlineHook,
  type MarkdownOptions,
  type MarkdownRenderable,
  type RenderNodeContext,
  RGBA,
  type ScrollBoxRenderable,
  SyntaxStyle,
  TextAttributes,
} from "@opentui/core";
import { useKeyboard, useRenderer, useTerminalDimensions } from "@opentui/react";
import { useEffect, useMemo, useRef, useState } from "react";
import { useOptionalApp } from "./app.tsx";
import * as c from "./colors.ts";
import { keyName } from "./keys.ts";
import { type LegendItem, NAV, type PriorityItem } from "./legend.ts";
import { extractLinks, type MdLink, stepLink } from "./md_links.ts";
import { highlightSpans, smartCase } from "./md_search.ts";
import { initNav, type Nav, navKey } from "./nav.ts";
import { C } from "./palette.ts";
import type { Row } from "./rows.ts";
import { matchColor, readable, type Tokens, useTheme } from "./theme.ts";
import { paint } from "./truecolor.ts";
import { Legend, Line, TooSmall } from "./ui.tsx";

export const MD_MIN = { w: 24, h: 5 };

/** Highlight scopes the bundled tree-sitter grammars and the markdown engine emit. */
export function syntaxStyle(tc: boolean, owner: unknown, k?: Tokens): SyntaxStyle {
  if (k) return themedStyle(tc, owner, k);
  const rgb = (hex: string) => RGBA.fromHex(paint(hex, tc));
  const fg = (hex: string, extra: Record<string, boolean> = {}) => ({ fg: rgb(hex), ...extra });
  return SyntaxStyle.fromStyles(
    {
      default: fg(C.text),
      "markup.heading": fg(c.blue400, { bold: true }),
      "markup.heading.1": fg(c.sky400, { bold: true, underline: true }),
      "markup.heading.2": fg(c.blue400, { bold: true }),
      "markup.heading.3": fg(c.teal400, { bold: true }),
      "markup.heading.4": fg(c.green400, { bold: true }),
      "markup.heading.5": fg(c.lime400, { bold: true }),
      "markup.heading.6": fg(c.slate400, { bold: true }),
      "markup.bold": fg(c.slate100, { bold: true }),
      "markup.strong": fg(c.slate100, { bold: true }),
      "markup.italic": fg(c.slate200, { italic: true }),
      "markup.strikethrough": fg(c.slate500),
      "markup.link": fg(c.cyan400, { underline: true }),
      "markup.link.label": fg(c.cyan400, { underline: true }),
      "markup.link.url": fg(c.slate500),
      "markup.raw": fg(c.amber400),
      "markup.list": fg(c.orange400),
      "markup.quote": fg(c.slate400, { italic: true }),
      keyword: fg(c.purple400, { bold: true }),
      string: fg(c.green400),
      comment: fg(c.slate500, { italic: true }),
      number: fg(c.orange400),
      boolean: fg(c.orange400),
      constant: fg(c.orange400),
      function: fg(c.blue400),
      "function.method": fg(c.blue400),
      type: fg(c.teal400),
      variable: fg(c.slate100),
      property: fg(c.sky400),
      operator: fg(c.pink400),
      punctuation: fg(c.slate400),
      tag: fg(c.red400),
      attribute: fg(c.amber400),
    },
    owner as never,
  );
}

/** What a key, a link handler or a history hook can do to the page. */
/** The same scopes drawn with the theme's tokens, so a viewer inside a Neovim float follows the colour scheme. */
function themedStyle(tc: boolean, owner: unknown, k: Tokens): SyntaxStyle {
  const rgb = (hex: string) => RGBA.fromHex(paint(hex, tc));
  const fg = (hex: string, extra: Record<string, boolean> = {}) => ({ fg: rgb(hex), ...extra });
  return SyntaxStyle.fromStyles(
    {
      default: fg(k.fg),
      "markup.heading": fg(k.section, { bold: true }),
      "markup.heading.1": fg(k.section, { bold: true, underline: true }),
      "markup.heading.2": fg(k.section, { bold: true }),
      "markup.heading.3": fg(k.title, { bold: true }),
      "markup.heading.4": fg(k.title, { bold: true }),
      "markup.heading.5": fg(k.label, { bold: true }),
      "markup.heading.6": fg(k.label, { bold: true }),
      "markup.bold": fg(k.fg, { bold: true }),
      "markup.strong": fg(k.fg, { bold: true }),
      "markup.italic": fg(k.fg, { italic: true }),
      "markup.strikethrough": fg(k.desc),
      "markup.link": fg(k.info, { underline: true }),
      "markup.link.label": fg(k.info, { underline: true }),
      "markup.link.url": fg(k.desc),
      "markup.raw": fg(readable(k.match, k.bg, k)),
      "markup.list": fg(k.bullet),
      "markup.quote": fg(k.desc, { italic: true }),
      keyword: fg(k.mode, { bold: true }),
      string: fg(k.ok),
      comment: fg(k.desc, { italic: true }),
      number: fg(k.warn),
      boolean: fg(k.warn),
      constant: fg(k.warn),
      function: fg(k.info),
      "function.method": fg(k.info),
      type: fg(k.title),
      variable: fg(k.fg),
      property: fg(k.info),
      operator: fg(k.fg),
      punctuation: fg(k.desc),
      tag: fg(k.danger),
      attribute: fg(k.warn),
    },
    owner as never,
  );
}

/** One heading of the page, as `MdViewApi.headings()` reports it. */
export interface MdHeading {
  /** Its place among the page's headings, from 0 (what `scrollToHeading(n)` takes). */
  index: number;
  /** 1 to 6. */
  level: number;
  /** The heading as shown (no `#`, no markup). */
  text: string;
  /** The row of the page it sits on: what `scrollTo` takes, and what `scrollTop()` reads when it is the first line. */
  row: number;
}

/** A custom renderer of one block: return a Renderable to show instead, or nothing (or `ctx.defaultRender()`) for the default. */
export type MdRenderBlock = NonNullable<MarkdownOptions["renderBlock"]>;
export type { MarkdownBlock, RenderNodeContext };

export interface MdViewApi {
  /** The first visible line of the document (what a history entry stores). */
  scrollTop(): number;
  /** Scroll so line `n` of the document (a row of the page) is the first visible one. */
  scrollTo(n: number): void;
  /**
   * The page's top-level headings in reading order, each with the row it sits on. Empty until the
   * page has been drawn once. A heading inside a quote or a list is not listed.
   */
  headings(): MdHeading[];
  /**
   * Scroll to a heading: by its position in `headings()`, or by its text (case does not matter).
   * Returns `false` when there is no such heading; the page does not move then.
   */
  scrollToHeading(target: number | string): boolean;
  /** Every link of the page, in reading order. */
  links: readonly MdLink[];
  /** The link the cursor is on (Tab and S-Tab move it), if any. */
  link(): MdLink | undefined;
  /** Close the viewer (calls `onQuit`). */
  quit(): void;
}

/** A key a plugin adds. It is bound and listed in the legend from this one table. */
export interface MdKey {
  /** A key name as `keyName` produces it: `s`, `C-o`, `return`. A plugin key wins over the viewer's own. */
  key: string;
  desc: string;
  run: (api: MdViewApi) => void;
  /** Higher drops first when the legend is narrow. Default 1. */
  priority?: number;
  /** Bound but not listed. Aliases only: every key that does something is in the legend. */
  hidden?: boolean;
}

/** Back and forward through the pages the app has shown. `H` goes back and `L` forward; each is bound and listed only while it can. */
export interface MdHistory {
  canBack: boolean;
  canForward: boolean;
  onBack: (api: MdViewApi) => void;
  onForward: (api: MdViewApi) => void;
}

export interface MdViewProps {
  content: string;
  title: string;
  /** Show the in-window legend. The nvim float already carries one in its border. */
  legend: boolean;
  truecolor: boolean;
  onQuit: () => void;
  /**
   * Turns the page's links into something to follow: `Tab` and `S-Tab` move to the next and
   * previous link (the page scrolls to it and the status line shows its target) and `⏎` calls this.
   * Without it the viewer has no link keys.
   */
  onLink?: (link: MdLink, api: MdViewApi) => void;
  /** Extra keys, bound and listed with the viewer's own. */
  keys?: readonly MdKey[];
  history?: MdHistory;
  /** The line to scroll to when the page appears (a history entry's saved position). */
  initialScroll?: number;
  /** Called with the legend of the current mode whenever it changes (an app hands it to `AppWindow`). */
  onLegend?: (items: PriorityItem[]) => void;
  /** The size to draw in. Default: the terminal. An app passes the inner size `AppWindow` gives it. */
  size?: { w: number; h: number };
  /** Draw with the theme's tokens (the colours of the editor) instead of this viewer's own palette. Default: yes inside an app, no for `md view`. */
  themed?: boolean;
  /** Draw the title bar. Default true; an app turns it off because the float's border has the title. */
  header?: boolean;
  /**
   * Whether the view takes keys. Default true. While false it binds none, and its legend is empty: a
   * view that is not the one the user is in (a side preview, a page behind a dialog) has no keys to list.
   */
  active?: boolean;
  /**
   * Draw a block yourself: called for each top-level block and each code block, as OpenTUI's
   * `<markdown renderBlock>`. `ctx.syntaxStyle` is the viewer's own (the theme's colours), so a code
   * block you draw keeps them. Keep the function stable (`useCallback`): a new one redraws the page.
   * Search and the heading api see the block either way.
   */
  renderBlock?: MdRenderBlock;
  /** Filled with the view's api while it is shown (read `headings()` and scroll without a key callback). */
  viewRef?: { current: MdViewApi | null };
}

/** What `n` and `/` can find: the markdown source of each block, with where it sits. */
interface Hit {
  offset: number;
}

/** The legend of the viewer: its own keys, then the link and history keys that are live, then the plugin's. */
export function mdLegend(o: { links: boolean; selected?: boolean; history?: MdHistory; keys?: readonly MdKey[] }): PriorityItem[] {
  const out: PriorityItem[] = NAV.slice(0, -1).map(([key, desc], i) => ({ key, desc, priority: i + 2 }));
  // ⏎ does nothing until Tab has chosen a link, so it is listed only then
  if (o.links) out.push({ key: "tab/S-tab", desc: "link", priority: 1 });
  if (o.links && o.selected) out.push({ key: "enter", desc: "follow", priority: 1 });
  if (o.history?.canBack) out.push({ key: "H", desc: "back", priority: 1 });
  if (o.history?.canForward) out.push({ key: "L", desc: "forward", priority: 1 });
  for (const k of o.keys ?? []) if (!k.hidden) out.push({ key: k.key, desc: k.desc, priority: k.priority ?? 1 });
  out.push({ key: "q/Esc", desc: "quit", priority: 0 });
  return out;
}

export function MdView(p: MdViewProps) {
  const { content, title, legend, truecolor: tc, onQuit, onLink, keys, history, header = true } = p;
  const active = p.active !== false;
  const term = useTerminalDimensions();
  const width = p.size?.w ?? term.width;
  const height = p.size?.h ?? term.height;
  const renderer = useRenderer();
  const sb = useRef<ScrollBoxRenderable>(null);
  const md = useRef<MarkdownRenderable>(null);
  // What the viewer records for search and the heading api is kept by the renderable that shows the block: the
  // markdown keeps a block's renderable (and does not call renderBlock again) while its text is unchanged, even
  // when a new page moves its id, and a changed block is recorded again over the old entry.
  const raws = useRef(new WeakMap<object, string>());
  const heads = useRef(new WeakMap<object, { level: number; text: string }>());
  const [nav, setNav] = useState<Nav>(initNav());
  const navRef = useRef(nav);
  const [, tick] = useState(0);
  const theme = useTheme();
  const inApp = useOptionalApp() !== null;
  const themed = p.themed ?? inApp;
  const style = useMemo(() => syntaxStyle(tc, renderer.nativeScene, themed ? theme.tokens : undefined), [tc, renderer, themed, theme]);
  /** Colours of the page: the theme's tokens, or the viewer's own palette. */
  const pal = themed
    ? {
        page: theme.transparent ? undefined : theme.tokens.bg,
        text: theme.tokens.fg,
        dim: theme.tokens.desc,
        match: matchColor(theme),
        warn: theme.tokens.warn,
        bar: theme.transparent ? undefined : theme.tokens.bg,
      }
    : { page: C.page, text: C.text, dim: C.dim, match: C.match, warn: C.warn, bar: C.bar };
  const links = useMemo(() => (onLink ? extractLinks(content) : []), [content, onLink]);
  const [linkAt, setLinkAt] = useState(-1);
  const linkRef = useRef(-1);
  linkRef.current = linkAt;

  // A new page starts with no link chosen and, when asked, at its saved position.
  // biome-ignore lint/correctness/useExhaustiveDependencies: only a new page resets
  useEffect(() => {
    setLinkAt(-1);
    setNav(initNav());
    navRef.current = initNav();
    const at = p.initialScroll;
    if (at && at > 0) {
      const t = setTimeout(() => sb.current?.scrollTo(at), 30);
      return () => clearTimeout(t);
    }
  }, [content]);

  const items = useMemo(
    () => (active ? mdLegend({ links: links.length > 0, selected: linkAt >= 0, history, keys }) : []),
    [active, links.length, linkAt, history, keys],
  );
  const legendKey = JSON.stringify(items);
  // biome-ignore lint/correctness/useExhaustiveDependencies: legendKey is the content of items
  useEffect(() => {
    p.onLegend?.(items);
  }, [legendKey]);

  const legendItems: LegendItem[] = items.map((i) => [i.key, i.desc]);
  const legendH = legend ? Math.max(1, Math.ceil(legendItems.length / Math.max(1, Math.floor(width / 18)))) : 0;
  const bodyH = Math.max(1, height - (header ? 2 : 1) - legendH);

  /** Scroll offsets (from the document top) of every block whose source matches. */
  const offsets = (q: string): number[] => {
    const m = md.current;
    if (!m || q === "") return [];
    const has = smartCase(q);
    const out: Hit[] = [];
    m.blocks.forEach((b) => {
      const raw = b.renderable ? raws.current.get(b.renderable) : undefined;
      if (raw !== undefined && has(raw) && b.renderable) out.push({ offset: b.renderable.y - m.y });
    });
    return [...new Set(out.map((h) => h.offset))].sort((a, b) => a - b);
  };

  const maxScroll = () => {
    const box = sb.current;
    return box ? Math.max(0, box.scrollHeight - box.viewport.height) : 0;
  };

  /** The scroll offset of the block a link sits in: the n-th link is searched for from the block of the one before. */
  const offsetOf = (idx: number): number | undefined => {
    const m = md.current;
    const link = links[idx];
    if (!m || !link) return undefined;
    const needles = [`](${link.href}`, `](<${link.href}`, `<${link.href}>`];
    const hasLink = (raw: string | undefined) => raw !== undefined && needles.some((n) => raw.includes(n));
    // Links in one block share it: the n-th link of a block is the n-th one before it, so count back.
    const before = links.slice(0, idx).filter((l) => l.href === link.href && l.text === link.text).length;
    let seen = 0;
    for (const b of m.blocks) {
      const raw = b.renderable ? raws.current.get(b.renderable) : undefined;
      if (!hasLink(raw)) continue;
      if (seen++ < before) continue;
      return b.renderable ? b.renderable.y - m.y : undefined;
    }
    return undefined;
  };

  /** The page's top-level headings with their rows: what the viewer's own `renderBlock` recorded, placed by the layout. */
  const headingList = (): MdHeading[] => {
    const m = md.current;
    if (!m) return [];
    const out: MdHeading[] = [];
    m.blocks.forEach((b) => {
      const h = b.renderable ? heads.current.get(b.renderable) : undefined;
      if (b.kind === "heading" && b.renderable && h)
        out.push({ index: out.length, level: h.level, text: h.text, row: b.renderable.y - m.y });
    });
    return out;
  };
  const scrollTo = (n: number) => sb.current?.scrollTo(Math.max(0, Math.min(n, maxScroll())));
  const api: MdViewApi = {
    scrollTop: () => sb.current?.scrollTop ?? 0,
    scrollTo,
    headings: headingList,
    scrollToHeading: (target) => {
      const list = headingList();
      const h = typeof target === "number" ? list[target] : list.find((x) => x.text.toLowerCase() === target.toLowerCase());
      if (!h) return false;
      scrollTo(h.row);
      return true;
    },
    links,
    link: () => links[linkRef.current],
    quit: onQuit,
  };
  // The api is rebuilt each render but reads only refs: the ref holds the latest, and goes when the view does.
  const viewRef = p.viewRef;
  useEffect(() => {
    if (viewRef) viewRef.current = api;
  });
  useEffect(
    () => () => {
      if (viewRef) viewRef.current = null;
    },
    [viewRef],
  );

  // What the viewer records for search and the heading api, then the plugin's own block renderer (or the default).
  const userRender = p.renderBlock;
  const renderBlock = useMemo<MdRenderBlock>(
    () => (block, ctx) => {
      const shown = userRender?.(block, ctx) ?? ctx.defaultRender();
      if (!shown) return shown;
      raws.current.set(shown, block.raw);
      if (block.kind === "heading") heads.current.set(shown, { level: block.level ?? 1, text: block.text });
      return shown;
    },
    [userRender],
  );
  // The committed search colours its matches inside the paragraphs, headings and table cells.
  const matchHex = pal.match;
  const inlineHook = useMemo<MarkdownInlineHook | undefined>(() => {
    if (nav.query === "") return undefined;
    const fg = RGBA.fromHex(paint(matchHex, tc));
    const attrs = TextAttributes.BOLD | TextAttributes.UNDERLINE;
    return (spans) => highlightSpans(spans, nav.query, fg, attrs);
  }, [nav.query, matchHex, tc]);

  useKeyboard((e) => {
    if (!active) return;
    const key = keyName(e);
    const box = sb.current;
    if (!key || !box) return;
    const idle = !navRef.current.searching && navRef.current.pending === "" && navRef.current.count === "";
    if (idle) {
      const mine = keys?.find((k) => k.key === key);
      if (mine) {
        mine.run(api);
        tick((n) => n + 1);
        return;
      }
      if (links.length > 0 && (key === "tab" || key === "S-tab")) {
        const next = stepLink(links.length, linkRef.current, key === "tab" ? 1 : -1);
        linkRef.current = next;
        setLinkAt(next);
        const off = offsetOf(next);
        if (off !== undefined) box.scrollTo(Math.max(0, Math.min(off, maxScroll())));
        return;
      }
      const cur = links[linkRef.current];
      if (onLink && key === "return" && cur) return onLink(cur, api);
      if (key === "H" && history?.canBack) return history.onBack(api);
      if (key === "L" && history?.canForward) return history.onForward(api);
    }
    const total = maxScroll() + 1;
    const here = { ...navRef.current, cursor: Math.min(box.scrollTop, total - 1) };
    const r = navKey(here, key, {
      total,
      page: box.viewport.height,
      matches: (q) => offsets(q).map((o) => Math.min(o, total - 1)),
    });
    navRef.current = r.nav;
    setNav(r.nav);
    if (r.action === "quit") return onQuit();
    if (r.nav.cursor !== here.cursor) box.scrollTo(r.nav.cursor);
    tick((n) => n + 1);
  });

  // The scroll position drives the percentage; poll it cheaply on each frame request.
  useEffect(() => {
    const t = setInterval(() => tick((n) => n + 1), 200);
    return () => clearInterval(t);
  }, []);

  if (width < MD_MIN.w || height < MD_MIN.h) return <TooSmall size={{ w: width, h: height }} min={MD_MIN} tc={tc} />;

  const box = sb.current;
  const max = maxScroll();
  const pct = max === 0 ? "All" : `${Math.round(((box?.scrollTop ?? 0) / max) * 100)}%`;
  const bar = (r: Row) => <Line tc={tc} row={r} />;
  const bg = pal.bar;
  const head: Row = [
    { t: ` ${title}`, fg: pal.text, bold: true, bg },
    { t: " ".repeat(Math.max(1, width - Bun.stringWidth(title) - pct.length - 3)), bg },
    { t: `${pct} `, fg: pal.dim, bg },
  ];
  const cur = links[linkAt];
  let status: Row;
  if (nav.searching)
    status = [
      { t: `/${nav.input}`, fg: pal.match },
      { t: "█", fg: pal.match },
    ];
  else if (nav.notFound) status = [{ t: `Pattern not found: ${nav.query}`, fg: pal.warn }];
  else if (cur) status = [{ t: ` ${linkAt + 1}/${links.length}  ${cur.text}  →  ${cur.href}`, fg: pal.match }];
  else if (nav.query !== "") status = [{ t: `/${nav.query}`, fg: pal.match }];
  else status = [{ t: header ? "" : ` ${pct}`, fg: pal.dim }];

  return (
    <box flexDirection="column" width={width} height={height} backgroundColor={pal.page ? paint(pal.page, tc) : undefined}>
      {header && bar(head)}
      <scrollbox ref={sb} height={bodyH} flexShrink={0} scrollY>
        <markdown
          ref={md}
          content={content}
          syntaxStyle={style}
          conceal
          fg={paint(pal.text, tc)}
          paddingX={1}
          renderBlock={renderBlock}
          inlineHook={inlineHook}
        />
      </scrollbox>
      {bar(status)}
      {legend && <Legend items={legendItems} width={width} minRows={legendH} tc={tc} />}
    </box>
  );
}
