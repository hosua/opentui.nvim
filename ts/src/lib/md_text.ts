// The text of a rendered markdown page, cell by cell: what the reader (lib/mdreader.tsx) moves its cursor through,
// searches and finds links in. A chunk (md_chunks.ts) is laid out once, off screen, and every piece of text it draws
// (paragraphs, table cells, list markers, code) is kept as a run: its text and the row and column it is drawn at.
import {
  BoxRenderable,
  type CliRenderer,
  type MarkdownInlineSpan,
  MarkdownRenderable,
  type Renderable,
  type SyntaxStyle,
  TextBuffer,
  TextBufferView,
  type TreeSitterClient,
} from "@opentui/core";

/** One piece of text of a chunk. Rows are relative to the chunk, columns to the page. */
export interface Run {
  text: string;
  /** The row of its first line. */
  row: number;
  /** The column of each line's first character (they differ only in centred and right-aligned table cells). */
  cols: number[];
  /** Where each drawn line starts in `text`. */
  starts: number[];
}

/** A stretch of a run: `[start, end)` in its text. */
export interface Span {
  run: number;
  start: number;
  end: number;
}

export interface TextLink extends Span {
  href: string;
}

export interface TextHeading {
  /** The first run of the heading, and the row it sits on. */
  row: number;
  /** The heading's name in links (GitHub's rule), without the `-1` a repeated one gets. */
  slug: string;
  /** Directly on the page, not in a quote or a list. */
  top: boolean;
}

export interface ChunkText {
  rows: number;
  runs: Run[];
  links: TextLink[];
  headings: TextHeading[];
  /** `id` and `name` attributes of raw HTML (`<a name="x">`), with the row of the block they are in. */
  ids: { id: string; row: number }[];
}

/** The columns a tab is drawn as (the core's default indicator width). */
const TAB = 2;
const segmenter = new Intl.Segmenter();
const PLAIN = /^[\x20-\x7e]*$/;

/** The columns `s` takes on screen. */
export function cellWidth(s: string): number {
  if (PLAIN.test(s)) return s.length;
  let w = 0;
  for (const part of s.split("\t")) w += Bun.stringWidth(part) + TAB;
  return w - TAB;
}

/** The characters of `s` as drawn, each with its place in the string and its width. */
export function glyphs(s: string): { at: number; ch: string; w: number }[] {
  if (PLAIN.test(s)) return Array.from(s, (ch, at) => ({ at, ch, w: 1 }));
  return Array.from(segmenter.segment(s), (g) => ({ at: g.index, ch: g.segment, w: cellWidth(g.segment) }));
}

/** Turns the column offsets the core reports for line starts (a line break counts as one) into string offsets. */
function lineStarts(text: string, cols: readonly number[]): number[] {
  if (cols.length <= 1) return [0];
  if (/^[\x20-\x7e\n]*$/.test(text)) return [...cols];
  const out: number[] = [];
  let col = 0;
  let k = 0;
  for (const g of segmenter.segment(text)) {
    while (k < cols.length && (cols[k] as number) <= col) {
      out.push(g.index);
      k++;
    }
    col += g.segment === "\n" || g.segment === "\r\n" ? 1 : cellWidth(g.segment);
  }
  while (k++ < cols.length) out.push(text.length);
  return out;
}

/** GitHub's heading name: lower case, punctuation dropped, spaces as dashes. `raw` is the heading's markdown. */
export function slugOf(raw: string): string {
  return raw
    .replace(/^ {0,3}#{1,6}[ \t]+/, "")
    .replace(/\r?\n[ \t]*(?:=+|-+)[ \t]*\s*$/, "")
    .replace(/[ \t]+#+[ \t]*\s*$/, "")
    .replace(/!?\[((?:[^\][\\]|\\.)*)\](?:\([^)]*\)|\[[^\]]*\])/g, "$1")
    .replace(/<[^>]*>/g, "")
    .replace(/(^|\s)_+(?=\S)|(\S)_+(?=\s|$)/g, "$1$2")
    .trim()
    .toLowerCase()
    .replace(/[^\p{L}\p{M}\p{N}\p{Pc}\- ]/gu, "")
    .replace(/ /g, "-");
}

/** A highlighter that finds nothing: the text is measured, not shown. */
const NO_HIGHLIGHT = { highlightOnce: async () => ({ highlights: [] }) } as unknown as TreeSitterClient;

interface Layout {
  left: number;
  top: number;
  width: number | null;
  height: number | null;
}
interface Scene {
  measureSnapshot(root: Renderable): number;
  getLayout(node: Renderable, rawYoga?: boolean): Layout;
}
interface Lines {
  lineStartCols: ArrayLike<number>;
  lineWidthCols: ArrayLike<number>;
}
/** The parts of a table the core keeps to itself. md_text.test.ts holds them to what is drawn. */
interface TableNode {
  _cells: { textBuffer: { getPlainText(): string }; textBufferView: { readonly lineInfo: Lines } }[][];
  _columnAlignments: string[];
  resolveLayoutWidthConstraint(w: number): number | undefined;
  computeLayout(w: number | undefined): { columnWidths: number[]; columnOffsets: number[]; rowOffsets: number[] };
  applyLayoutToViews(l: unknown): void;
  getHorizontalCellPadding(): number;
}

type Found = { text: string; links: { start: number; end: number; href: string }[] };

/** The links of a block's spans, joined: a label and its ` (target)` are one link. */
export function linksOf(spans: readonly MarkdownInlineSpan[]): Found {
  let text = "";
  const links: Found["links"] = [];
  spans.forEach((s, i) => {
    const start = text.length;
    text += s.text;
    const href = s.link?.url;
    if (!href) return;
    const last = links.at(-1);
    const between = last ? text.slice(last.end, start) : "";
    // a label is followed by ` (url)` when the page shows the target: the space between the two is not linked
    const joined = last?.href === href && (between === "" || (between === " " && s.text.startsWith("(") && spans[i - 1]?.text === " "));
    if (last && joined) last.end = text.length;
    else links.push({ start, end: text.length, href });
  });
  return { text, links };
}

/**
 * An inline hook for Markdown: a link shows its label only, without the ` (target)` the core draws after it. The spans
 * of that part are a space, `(`, the target and `)`, the last three linked. A link without a label keeps its target.
 */
export function labelsOnly(spans: MarkdownInlineSpan[]): MarkdownInlineSpan[] {
  const out: MarkdownInlineSpan[] = [];
  for (let i = 0; i < spans.length; i++) {
    const url = spans[i - 1]?.link?.url;
    const [gap, open, target, end] = spans.slice(i, i + 4);
    const shown =
      url !== undefined &&
      gap?.text === " " &&
      !gap.link &&
      open?.text === "(" &&
      target?.text === url &&
      end?.text === ")" &&
      [open, target, end].every((s) => s?.link?.url === url);
    if (shown) i += 3;
    else out.push(spans[i] as MarkdownInlineSpan);
  }
  return out;
}

export interface TextOptions {
  renderer: CliRenderer;
  style: SyntaxStyle;
  width: number;
  paddingX: number;
  /** The page is drawn with `labelsOnly`. */
  labelsOnly?: boolean;
}

/** Lays chunks out off screen, one at a time, and reads their text. Alive until `close()`. */
export class TextMeasurer {
  private readonly scene: Scene;
  private readonly box: BoxRenderable;
  private readonly md: MarkdownRenderable;
  private prose: Found[] = [];
  private cells: Found[] = [];
  private raws = new Map<Renderable, string>();
  /** Wraps a text the way the page does: a renderable lays its text out only when it is drawn. */
  private readonly text: TextBuffer;
  private readonly view: TextBufferView;
  private closed = false;

  constructor(private readonly o: TextOptions) {
    this.scene = (o.renderer as unknown as { nativeScene: Scene }).nativeScene;
    this.text = TextBuffer.create(o.renderer.widthMethod, o.renderer.nativeScene);
    this.view = TextBufferView.create(this.text);
    this.view.setWrapMode("word");
    this.box = new BoxRenderable(o.renderer, { width: o.width, flexDirection: "column", flexShrink: 0 });
    this.md = new MarkdownRenderable(o.renderer, {
      content: "",
      syntaxStyle: o.style,
      conceal: true,
      paddingX: o.paddingX,
      treeSitterClient: NO_HIGHLIGHT,
      inlineHook: (all, ctx) => {
        const spans = o.labelsOnly ? labelsOnly(all) : all;
        (ctx.tableCell ? this.cells : this.prose).push(linksOf(spans));
        return spans;
      },
      renderBlock: (block, ctx) => {
        const shown = ctx.defaultRender();
        if (shown) this.raws.set(shown, block.raw);
        return shown;
      },
    });
    this.box.add(this.md);
  }

  measure(src: string): ChunkText {
    if (this.closed) throw new Error("measurer closed");
    // the core keeps the renderable of a block that did not change, and does not call the hooks for it: start clean
    this.md.content = "";
    this.prose = [];
    this.cells = [];
    this.raws = new Map();
    this.md.content = src;
    const rows = this.scene.measureSnapshot(this.box);
    const out: ChunkText = { rows, runs: [], links: [], headings: [], ids: [] };
    const heads = new Set<Renderable>();
    for (const b of this.md.blocks) if (b.kind === "heading" && b.renderable) heads.add(b.renderable);
    this.walk(this.md, 0, 0, this.o.width, heads, out);
    return out;
  }

  /** Takes the next recorded block with this text: the blocks and the renderables come in the same order. */
  private take(from: Found[], text: string): Found["links"] {
    const i = from.findIndex((f) => f.text === text);
    return i < 0 ? [] : (from.splice(i, 1)[0] as Found).links;
  }

  private add(
    out: ChunkText,
    text: string,
    info: Lines,
    row: number,
    col: number,
    width: number,
    align: string,
    links: Found["links"],
  ): void {
    const starts = lineStarts(text, Array.from(info.lineStartCols));
    const cols = starts.map((_, i) => {
      const room = Math.max(0, width - (info.lineWidthCols[i] ?? 0));
      return col + (align === "center" ? Math.floor(room / 2) : align === "right" ? room : 0);
    });
    const run = out.runs.length;
    out.runs.push({ text, row, cols, starts });
    for (const l of links) out.links.push({ run, ...l });
  }

  private wrap(text: string, width: number): Lines {
    if (!text.includes("\n") && text.length <= width && PLAIN.test(text)) return { lineStartCols: [0], lineWidthCols: [text.length] };
    this.text.setText(text);
    this.view.setWrapWidth(width);
    return this.view.lineInfo;
  }

  private walk(r: Renderable, row: number, col: number, width: number, heads: ReadonlySet<Renderable>, out: ChunkText): void {
    const raw = this.raws.get(r);
    if (raw?.includes("<"))
      for (const m of raw.matchAll(/<[a-z][^>]*\s(?:id|name)\s*=\s*["']?([^"'\s>]+)/gi)) out.ids.push({ id: m[1] as string, row });
    const text = (r as unknown as { plainText?: unknown }).plainText;
    if (typeof text === "string") {
      if (heads.has(r)) out.headings.push({ row, slug: slugOf(raw ?? text), top: raw !== undefined });
      this.add(out, text, this.wrap(text, Math.max(1, width)), row, col, width, "left", this.take(this.prose, text));
      return;
    }
    if (Array.isArray((r as unknown as TableNode)._cells)) {
      const t = r as unknown as TableNode;
      const l = t.computeLayout(t.resolveLayoutWidthConstraint(width));
      t.applyLayoutToViews(l);
      const pad = t.getHorizontalCellPadding();
      t._cells.forEach((cells, y) => {
        cells.forEach((cell, x) => {
          const w = Math.max(1, (l.columnWidths[x] ?? 1) - pad);
          const at = cell.textBuffer.getPlainText();
          const top = row + (l.rowOffsets[y] ?? 0) + 1;
          const left = col + (l.columnOffsets[x] ?? 0) + 1 + Math.floor(pad / 2);
          this.add(out, at, cell.textBufferView.lineInfo, top, left, w, t._columnAlignments[x] ?? "left", this.take(this.cells, at));
        });
      });
      return;
    }
    for (const c of r.getChildren()) {
      const at = this.scene.getLayout(c as Renderable, true);
      this.walk(c as Renderable, row + at.top, col + at.left, at.width ?? width, heads, out);
    }
  }

  close(): void {
    if (this.closed) return;
    this.closed = true;
    this.md.content = "";
    this.box.destroy();
    this.view.destroy();
    this.text.destroy();
  }
}

/** The index of the line of `run` the character at `at` is drawn on. */
export function lineOf(run: Run, at: number): number {
  let lo = 0;
  let hi = run.starts.length - 1;
  while (lo < hi) {
    const mid = (lo + hi + 1) >> 1;
    if ((run.starts[mid] as number) <= at) lo = mid;
    else hi = mid - 1;
  }
  return lo;
}

/** The text of one drawn line of a run. */
export function lineText(run: Run, line: number): string {
  return run.text.slice(run.starts[line], run.starts[line + 1] ?? run.text.length).replace(/\r?\n$/, "");
}

/** Where `[start, end)` of a run is drawn: one piece per line it touches, rows relative to the chunk. */
export function pieces(run: Run, start: number, end: number): { row: number; col: number; text: string }[] {
  const out: { row: number; col: number; text: string }[] = [];
  for (let i = lineOf(run, start); i < run.starts.length && (run.starts[i] as number) < end; i++) {
    const from = run.starts[i] as number;
    const line = lineText(run, i);
    const a = Math.max(0, start - from);
    const text = line.slice(a, end - from);
    if (text !== "") out.push({ row: run.row + i, col: (run.cols[i] as number) + cellWidth(line.slice(0, a)), text });
  }
  return out;
}

/** One character on a row of a chunk. */
export interface Cell {
  col: number;
  w: number;
  ch: string;
  run: number;
  at: number;
}

/** The characters drawn on `row` of a chunk, left to right. */
export function cellsOn(chunk: ChunkText, row: number): Cell[] {
  const out: Cell[] = [];
  chunk.runs.forEach((r, run) => {
    const line = row - r.row;
    if (line < 0 || line >= r.starts.length) return;
    let col = r.cols[line] as number;
    for (const g of glyphs(lineText(r, line))) {
      if (g.w > 0) out.push({ col, w: g.w, ch: g.ch, run, at: (r.starts[line] as number) + g.at });
      col += g.w;
    }
  });
  return out.sort((a, b) => a.col - b.col);
}
