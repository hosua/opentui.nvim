// `md view`: a full-screen vim-like markdown viewer. OpenTUI's Markdown component draws
// the document (tree-sitter highlights the fenced code); the keys come from lib/nav.ts so
// they match every other opentui-nvim app.
import { type MarkdownRenderable, RGBA, type ScrollBoxRenderable, SyntaxStyle } from "@opentui/core";
import { useKeyboard, useRenderer, useTerminalDimensions } from "@opentui/react";
import { useEffect, useMemo, useRef, useState } from "react";
import * as c from "../lib/colors.ts";
import { keyName } from "../lib/keys.ts";
import { type LegendItem, NAV } from "../lib/legend.ts";
import { initNav, type Nav, navKey } from "../lib/nav.ts";
import { C } from "../lib/palette.ts";
import type { Row } from "../lib/rows.ts";
import { paint } from "../lib/truecolor.ts";
import { Legend, Line, TooSmall } from "../lib/ui.tsx";

export const MIN = { w: 24, h: 5 };

/** Highlight scopes the bundled tree-sitter grammars and the markdown engine emit. */
export function syntaxStyle(tc: boolean, owner: unknown): SyntaxStyle {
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

export interface MdViewProps {
  content: string;
  title: string;
  /** Show the in-window legend. The nvim float already carries one in its border. */
  legend: boolean;
  truecolor: boolean;
  onQuit: () => void;
}

/** What `n` and `/` can find: the markdown source of each block, with where it sits. */
interface Hit {
  offset: number;
}

const smartCase = (q: string) => (q === q.toLowerCase() ? (s: string) => s.toLowerCase().includes(q) : (s: string) => s.includes(q));

export function MdView({ content, title, legend, truecolor: tc, onQuit }: MdViewProps) {
  const { width, height } = useTerminalDimensions();
  const renderer = useRenderer();
  const sb = useRef<ScrollBoxRenderable>(null);
  const md = useRef<MarkdownRenderable>(null);
  const raws = useRef(new Map<number, string>());
  const [nav, setNav] = useState<Nav>(initNav());
  const navRef = useRef(nav);
  const [, tick] = useState(0);
  const style = useMemo(() => syntaxStyle(tc, renderer.nativeScene), [tc, renderer]);

  const legendItems: LegendItem[] = NAV;
  const legendH = legend ? Math.max(1, Math.ceil(legendItems.length / Math.max(1, Math.floor(width / 18)))) : 0;
  const bodyH = Math.max(1, height - 2 - legendH);

  /** Scroll offsets (from the document top) of every block whose source matches. */
  const offsets = (q: string): number[] => {
    const m = md.current;
    if (!m || q === "") return [];
    const has = smartCase(q);
    const out: Hit[] = [];
    m.blocks.forEach((b, i) => {
      const raw = raws.current.get(i);
      if (raw !== undefined && has(raw) && b.renderable) out.push({ offset: b.renderable.y - m.y });
    });
    return [...new Set(out.map((h) => h.offset))].sort((a, b) => a - b);
  };

  const maxScroll = () => {
    const box = sb.current;
    return box ? Math.max(0, box.scrollHeight - box.viewport.height) : 0;
  };

  useKeyboard((e) => {
    const key = keyName(e);
    const box = sb.current;
    if (!key || !box) return;
    const total = maxScroll() + 1;
    const cur = { ...navRef.current, cursor: Math.min(box.scrollTop, total - 1) };
    const r = navKey(cur, key, {
      total,
      page: box.viewport.height,
      matches: (q) => offsets(q).map((o) => Math.min(o, total - 1)),
    });
    navRef.current = r.nav;
    setNav(r.nav);
    if (r.action === "quit") return onQuit();
    if (r.nav.cursor !== cur.cursor) box.scrollTo(r.nav.cursor);
    tick((n) => n + 1);
  });

  // The scroll position drives the percentage; poll it cheaply on each frame request.
  useEffect(() => {
    const t = setInterval(() => tick((n) => n + 1), 200);
    return () => clearInterval(t);
  }, []);

  if (width < MIN.w || height < MIN.h) return <TooSmall size={{ w: width, h: height }} min={MIN} tc={tc} />;

  const box = sb.current;
  const max = maxScroll();
  const pct = max === 0 ? "All" : `${Math.round(((box?.scrollTop ?? 0) / max) * 100)}%`;
  const bar = (r: Row) => <Line tc={tc} row={r} />;
  const bg = C.bar;
  const head: Row = [
    { t: ` ${title}`, fg: C.text, bold: true, bg },
    { t: " ".repeat(Math.max(1, width - Bun.stringWidth(title) - pct.length - 3)), bg },
    { t: `${pct} `, fg: C.dim, bg },
  ];
  let status: Row;
  if (nav.searching)
    status = [
      { t: `/${nav.input}`, fg: C.match },
      { t: "█", fg: C.match },
    ];
  else if (nav.notFound) status = [{ t: `Pattern not found: ${nav.query}`, fg: C.warn }];
  else if (nav.query !== "") status = [{ t: `/${nav.query}`, fg: C.match }];
  else status = [{ t: "", fg: C.dim }];

  return (
    <box flexDirection="column" width={width} height={height} backgroundColor={paint(C.page, tc)}>
      {bar(head)}
      <scrollbox ref={sb} height={bodyH} flexShrink={0} scrollY>
        <markdown
          ref={md}
          content={content}
          syntaxStyle={style}
          conceal
          fg={paint(C.text, tc)}
          paddingX={1}
          renderBlock={(block, ctx) => {
            raws.current.set(block.index, block.raw);
            return ctx.defaultRender();
          }}
        />
      </scrollbox>
      {bar(status)}
      {legend && <Legend items={legendItems} width={width} minRows={legendH} tc={tc} />}
    </box>
  );
}

export const MD_HELP = `Usage: opentui-nvim md view [--file FILE | --url URL | -] [options]

Open a full-screen, vim-like markdown viewer. Fenced code is highlighted with tree-sitter.

Input (one of; default is stdin):
  --file FILE      a markdown file
  --url URL        fetch URL, convert HTML with mdream, show it (cached in --cache)
  -                read markdown from stdin

Options:
  --title T        title in the header bar (default: file name, URL or first heading)
  --cache DIR      cache fetched pages here, keyed by URL
  --refresh        ignore the cache entry and fetch again
  --redirects MODE with --url: same-origin (default), any or none. A redirect to another host
                   or a non-2xx status is an error ("could not fetch URL: REASON", exit 1).
  --select SEL     with --url: keep only elements matching SEL (repeatable)
  --main           with --url: isolate the main content area
  --no-legend      hide the key legend (the nvim float already shows one)
  --truecolor / --no-truecolor
                   force 24-bit colour on or off (default: saved choice, then COLORTERM)
  -h, --help       show this help

Keys: j k move, gg G first and last, ^d ^u half page, ^f ^b page, / search,
n N next and previous match, q or Esc quit. Counts work (5j, 12G). Nothing else is bound.

Exit codes: 0 ok, 1 could not read the input or start the UI, 2 bad usage.
`;
