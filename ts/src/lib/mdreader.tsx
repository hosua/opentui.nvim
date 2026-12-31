// MdReader: a markdown page to read, with a cursor (vim's motions), a search of its own, links to follow and a jump
// list. The page cannot be edited. lib/md_reader.ts decides what a key does; this file draws it: the chunks near the
// view through OpenTUI's Markdown, and the matches, the link and the cursor as cells on top of them.
import { type MouseEvent, RGBA, type SyntaxStyle } from "@opentui/core";
import { useKeyboard, usePaste, useRenderer } from "@opentui/react";
import { memo, useEffect, useLayoutEffect, useMemo, useReducer, useRef } from "react";
import { keyName } from "./keys.ts";
import type { PriorityItem } from "./legend.ts";
import { BLOCK_GAP, collect, isBusy } from "./md_layout.ts";
import type { Hit, PageLink } from "./md_page.ts";
import { type Measure, Reader, type ReaderPlace, type ReaderStart } from "./md_reader.ts";
import { labelsOnly, TextMeasurer } from "./md_text.ts";
import { syntaxStyle } from "./mdview.tsx";
import { clip, fit, type Row, width } from "./rows.ts";
import { onMatch, readable, useTheme } from "./theme.ts";
import { paint } from "./truecolor.ts";
import { Line, TooSmall } from "./ui.tsx";

export type { ReaderPlace, ReaderStart } from "./md_reader.ts";

export const READER_MIN = { w: 20, h: 3 };

/** Milliseconds of layout and search between two looks at the keyboard. */
const SLICE_MS = 8;
/** The first slice of a new text: enough for an ordinary file, so it never shows as loading. */
const FIRST_MS = 40;
/** How often a counter that is still running is drawn. */
const COUNT_MS = 80;
/** Source characters laid out between two forced collections: the renderables of a laid out chunk are garbage. */
const GC_EVERY = 512 * 1024;

export interface MdReaderApi {
  /** Where the cursor is: hand it back as `start = { place }` to open there. */
  place(): ReaderPlace;
  /** Go to a heading (`#its-name`) or HTML id of the page. */
  toAnchor(name: string): void;
  /** Go to the n-th heading (from 0) directly on the page, -1 for the top. */
  toHeading(n: number): void;
  /** Say something in the status line until the next key. */
  note(text: string): void;
}

export interface MdReaderProps {
  content: string;
  /** Names the document: another `id` is another page (it opens at `start`), the same one with new `content` is an edit. */
  id: string;
  start?: ReaderStart;
  size: { w: number; h: number };
  /** Whether the reader takes keys. Default true. */
  active?: boolean;
  onQuit: () => void;
  /** `⏎` on a link that leaves the page. Links to a heading (`#name`) are followed by the reader. */
  onLink?: (link: { text: string; href: string }) => void;
  /** `C-o` with no jump left to undo. Without it the key does nothing then. */
  onBack?: () => void;
  /** Called with the legend of the current mode whenever it changes. */
  onLegend?: (items: PriorityItem[]) => void;
  /** Called when the cursor or the view has moved. */
  onMove?: (place: ReaderPlace) => void;
  /** Keys of the app's own, listed in the legend. They win over the reader's, but not over typing a search. */
  keys?: readonly { key: string; desc: string; run: () => void }[];
  viewRef?: { current: MdReaderApi | null };
  /** `false` shows a link as its label alone; the status line still says where it goes. Default true. */
  linkTargets?: boolean;
}

const Block = memo(function Block(p: { src: string; style: SyntaxStyle; fg: string | undefined; gap: number; labels: boolean }) {
  return (
    <markdown
      content={p.src}
      syntaxStyle={p.style}
      conceal
      fg={p.fg}
      paddingX={1}
      marginTop={p.gap}
      inlineHook={p.labels ? labelsOnly : undefined}
    />
  );
});

const SPIN = ["⠋", "⠙", "⠹", "⠸", "⠼", "⠴", "⠦", "⠧", "⠇", "⠏"];

export function MdReader(p: MdReaderProps) {
  const active = p.active !== false;
  const labels = p.linkTargets === false;
  const renderer = useRenderer();
  const theme = useTheme();
  const k = theme.tokens;
  const tc = theme.truecolor;
  const [, draw] = useReducer((n: number) => n + 1, 0);
  const style = useMemo(() => syntaxStyle(tc, renderer.nativeScene, k), [tc, renderer, k]);
  const small = p.size.w < READER_MIN.w || p.size.h < READER_MIN.h;
  // one row for the status line, one column for the scroll bar
  const bodyH = Math.max(1, p.size.h - 1);
  const bodyW = Math.max(1, p.size.w - 1);

  // ---- the layout runs off screen, in one measurer per width
  const lay = useRef<{ w: number; m: TextMeasurer | null; since: number }>({ w: bodyW, m: null, since: 0 });
  const measure: Measure = (src) => {
    const l = lay.current;
    try {
      l.m ??= new TextMeasurer({ renderer, style, width: l.w, paddingX: 1, labelsOnly: labels });
      const t = l.m.measure(src);
      l.since += src.length;
      if (l.since >= GC_EVERY) {
        l.since = 0;
        collect();
      }
      return t;
    } catch (e) {
      if (isBusy(e)) return null;
      throw e;
    }
  };
  const reader = useRef<Reader | null>(null);
  const shown = useRef({ id: p.id, content: p.content });
  const fresh = useRef(true);
  if (!reader.current) reader.current = new Reader(p.content, measure, p.start);
  const r = reader.current;
  if (shown.current.id !== p.id || shown.current.content !== p.content) fresh.current = true;
  if (shown.current.id !== p.id) r.load(p.content, p.start ?? { heading: -1 });
  else if (shown.current.content !== p.content) r.load(p.content);
  shown.current = { id: p.id, content: p.content };
  if (lay.current.w !== bodyW) {
    lay.current.m?.close();
    lay.current = { w: bodyW, m: null, since: 0 };
    r.reflow(measure);
  }
  if (r.height !== bodyH) r.resize(bodyH);

  // ---- slow work: a slice, then a look at the keyboard
  const timer = useRef<ReturnType<typeof setTimeout> | null>(null);
  const drawn = useRef(0);
  const frame = useRef(0);
  const pump = () => {
    if (timer.current || !r.busy) return;
    if (fresh.current) {
      fresh.current = false;
      tick(FIRST_MS);
    } else timer.current = setTimeout(tick, 0);
  };
  const look = () => `${r.top}:${r.row}:${r.col}:${r.note}:${r.looking}`;
  const tick = (ms = SLICE_MS) => {
    timer.current = null;
    const was = look();
    const rows = r.page.total;
    const ok = r.work(ms);
    const now = performance.now();
    const filled = rows < r.top + 2 * bodyH && r.page.total !== rows;
    if (look() !== was || filled || !r.busy || now - drawn.current >= COUNT_MS) {
      drawn.current = now;
      frame.current++;
      draw();
    }
    if (r.busy) timer.current = setTimeout(tick, ok ? 0 : 8);
    else if (lay.current.m) {
      lay.current.m.close();
      lay.current.m = null;
      collect();
    }
  };
  useLayoutEffect(pump);
  useEffect(
    () => () => {
      if (timer.current) clearTimeout(timer.current);
      lay.current.m?.close();
      lay.current.m = null;
    },
    [],
  );

  // ---- what the app hears
  const typing = r.search()?.typing === true;
  const own = typing ? [] : (p.keys ?? []);
  const items = active ? [...own.map(({ key, desc }) => ({ key, desc, priority: 2 })), ...r.legend(p.onBack !== undefined)] : [];
  const legendKey = JSON.stringify(items);
  // biome-ignore lint/correctness/useExhaustiveDependencies: legendKey is the content of items
  useEffect(() => {
    p.onLegend?.(items);
  }, [legendKey]);
  const moved = `${r.top}:${r.row}:${r.col}`;
  // biome-ignore lint/correctness/useExhaustiveDependencies: moved is the cue
  useEffect(() => {
    if (r.page.count > 0) p.onMove?.(r.place());
  }, [moved]);
  useEffect(() => {
    if (!p.viewRef) return;
    p.viewRef.current = {
      place: () => r.place(),
      toAnchor: (name) => {
        r.toAnchor(name);
        draw();
      },
      toHeading: (n) => {
        r.toHeading(n);
        draw();
      },
      note: (text) => {
        r.note = text;
        draw();
      },
    };
  });

  useKeyboard((e) => {
    if (!active || small) return;
    const key = keyName(e);
    if (!key) return;
    const mine = own.find((x) => x.key === key);
    if (mine) return mine.run();
    const act = r.key(key);
    if (act && "quit" in act) return p.onQuit();
    if (act && "back" in act) p.onBack?.();
    if (act && "link" in act) {
      const { href } = act.link;
      if (href.startsWith("#")) r.toAnchor(href);
      else p.onLink?.({ href, text: linkText(r, act.link) });
    }
    draw();
  });
  usePaste((e) => {
    if (!active) return;
    r.insert(new TextDecoder().decode((e as unknown as { bytes: Uint8Array }).bytes));
    draw();
  });

  if (small) return <TooSmall size={p.size} min={READER_MIN} tc={tc} />;

  // ---- the chunks the view touches, plus a screen on each side (their code is highlighted before it scrolls in)
  const { page } = r;
  const first = page.count > 0 ? page.chunkAt(Math.max(0, r.top - bodyH)) : 0;
  const last = page.count > 0 ? page.chunkAt(r.top + 2 * bodyH) : -1;
  const bg = theme.transparent ? undefined : k.bg;
  const fg = paint(k.fg, tc);

  // ---- marks on top of the text
  const marks: { row: number; col: number; text: string; fg: string; bg: string; bold?: boolean; underline?: boolean }[] = [];
  const inView = (row: number) => row >= r.top && row < r.top + bodyH;
  const mark = (h: Hit, look: { fg: string; bg: string; bold?: boolean; underline?: boolean }) => {
    for (const s of page.pieces(h))
      if (inView(s.row)) marks.push({ row: s.row - r.top, col: s.col, text: s.text.replace(/\t/g, "  "), ...look });
  };
  const link = page.count > 0 ? r.link() : undefined;
  if (link) mark(link, { fg: readable(k.bg, k.info, k), bg: k.info, bold: true, underline: true });
  const here = r.here();
  for (const h of r.matches(r.top, r.top + bodyH)) {
    const on = h.chunk === here.chunk && h.run === here.run && h.start <= here.at && here.at < h.end;
    mark(
      h,
      on ? { fg: onMatch(theme), bg: k.match, bold: true } : { fg: readable(k.match, k.select_bg, k), bg: k.select_bg, underline: true },
    );
  }
  const cell = r.cell();
  if (page.count > 0 && inView(r.row))
    marks.push({ row: r.row - r.top, col: cell?.col ?? 1, text: !cell || cell.ch === "\t" ? " " : cell.ch, fg: k.bg, bg: k.fg });

  // ---- the status line: the prompt or the locked search at the left, then the link, the place at the right
  const search = r.search();
  const spin = SPIN[frame.current % SPIN.length] as string;
  const right = !page.complete
    ? `${spin} loading ${Math.floor((page.count / page.chunks.length) * 100)}% `
    : page.total <= bodyH
      ? "All "
      : `${Math.round((r.top / (page.total - bodyH)) * 100)}% `;
  const left: Row = [];
  if (search) {
    const chip = k.select_bg;
    const some = (n: number) => String(n).replace(/\B(?=(\d{3})+$)/g, " ");
    const count =
      search.query === ""
        ? ""
        : search.complete
          ? search.total === 0
            ? "no matches"
            : `${some(search.at ?? 0)}/${some(search.total)}`
          : `${search.at === undefined || search.total === 0 ? "…" : some(search.at)}/${some(search.total)}… ${spin}`;
    const room = Math.max(4, p.size.w - width(count) - 8);
    // the end of a long query is what is being typed
    const q = width(search.query) > room ? `…${search.query.slice(-(room - 1))}` : search.query;
    left.push({ t: " /", fg: readable(k.key, chip, k), bold: true, bg: chip }, { t: q, fg: readable(k.fg, chip, k), bg: chip });
    if (search.typing) left.push({ t: "█", fg: readable(k.fg, chip, k), bg: chip });
    if (count !== "") {
      const none = search.complete && search.total === 0;
      left.push({ t: `  ${count}`, fg: readable(none ? k.warn : k.desc, chip, k), bg: chip });
    }
    left.push({ t: " ", bg: chip });
  }
  const used = left.reduce((n, s) => n + width(s.t), 0);
  const free = Math.max(0, p.size.w - used - width(right) - 2);
  if (r.note !== "") left.push({ t: clip(` ${r.note}`, free), fg: k.warn, bg });
  else if (r.looking) left.push({ t: clip(` ${spin} looking for it`, free), fg: k.desc, bg });
  else if (link && !search?.typing) left.push({ t: clip(` ${page.linkNumber(link)}/${page.links}  → ${link.href}`, free), fg: k.info, bg });
  const status = fit(left, Math.max(0, p.size.w - width(right)), bg);
  status.push({ t: right, fg: k.desc, bg });

  // ---- the scroll bar
  const thumb = Math.max(1, Math.round((bodyH * bodyH) / Math.max(bodyH, page.total)));
  const thumbAt = page.total <= bodyH ? -1 : Math.round(((bodyH - thumb) * r.top) / (page.total - bodyH));

  const wheel = (e: MouseEvent) => {
    if (!active || !e.scroll) return;
    const by = Math.max(1, Math.round(e.scroll.delta)) * 3;
    if (e.scroll.direction === "down") r.scroll(by);
    else if (e.scroll.direction === "up") r.scroll(-by);
    draw();
  };
  const press = (e: MouseEvent) => {
    if (!active) return;
    const box = e.currentTarget as { x: number; y: number } | null;
    r.click(e.y - (box?.y ?? 0), e.x - (box?.x ?? 0));
    draw();
  };

  return (
    <box flexDirection="column" width={p.size.w} height={p.size.h} backgroundColor={paint(bg, tc)}>
      <box height={bodyH} width={p.size.w} flexShrink={0} overflow="hidden" onMouseScroll={wheel} onMouseDown={press}>
        {last >= first && (
          <box position="absolute" left={0} top={(page.starts[first] as number) - r.top} width={bodyW} flexDirection="column">
            {page.chunks.slice(first, last + 1).map((c, i) => (
              <Block key={first + i} src={c.src} style={style} fg={fg} gap={i > 0 && !c.tight ? BLOCK_GAP : 0} labels={labels} />
            ))}
          </box>
        )}
        {marks.map((m, i) => (
          <text
            key={i}
            position="absolute"
            left={m.col}
            top={m.row}
            height={1}
            wrapMode="none"
            selectable={false}
            fg={paint(m.fg, tc)}
            bg={paint(m.bg, tc)}
            attributes={(m.bold ? 1 : 0) | (m.underline ? 8 : 0)}
          >
            {m.text}
          </text>
        ))}
        {thumbAt >= 0 && (
          <box
            position="absolute"
            left={bodyW}
            top={thumbAt}
            width={1}
            height={thumb}
            backgroundColor={RGBA.fromHex(paint(k.dim, tc) as string)}
          />
        )}
      </box>
      <Line row={status} tc={tc} />
    </box>
  );
}

function linkText(r: Reader, l: PageLink): string {
  return r.page.texts[l.chunk]?.runs[l.run]?.text.slice(l.start, l.end) ?? "";
}
