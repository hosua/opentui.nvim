// The row layout of a chunked markdown page (see md_chunks.ts): how tall each chunk is, where it starts, and which
// chunks a window of rows touches. Heights come from a measuring renderable that is built once, holds one chunk at a
// time and is destroyed afterwards, so the page costs memory only for the chunks in view.
import {
  BoxRenderable,
  type CliRenderer,
  type MarkdownOptions,
  MarkdownRenderable,
  type Renderable,
  type SyntaxStyle,
  type TreeSitterClient,
} from "@opentui/core";

/** The rows between two top-level blocks. The core puts one empty row between them (md_layout.test.ts checks it). */
export const BLOCK_GAP = 1;

/** One heading of a chunk, with the row it sits on inside the chunk. */
export interface ChunkHeading {
  row: number;
  level: number;
  text: string;
}

/** One block a search or a link lookup can land in: its source and the row it starts on inside the chunk. */
export interface ChunkBlock {
  row: number;
  raw: string;
}

export interface Measured {
  /** Rows the chunk is tall. */
  rows: number;
  headings: ChunkHeading[];
  /** Only when asked for (`blocks`): every block the viewer's renderBlock saw. */
  blocks?: ChunkBlock[];
}

export interface MeasureOptions {
  renderer: CliRenderer;
  style: SyntaxStyle;
  /** Rows are laid out at this width (the scrollbox's viewport). */
  width: number;
  /** The viewer's own colour and text options, so the chunk wraps and renders as it does on screen. */
  fg?: MarkdownOptions["fg"];
  paddingX: number;
  conceal: boolean;
  /** The plugin's block renderer, which can change a block's height. */
  renderBlock?: MarkdownOptions["renderBlock"];
}

/** A highlighter that finds nothing, for text that is measured and not shown. */
const NO_HIGHLIGHT = { highlightOnce: async () => ({ highlights: [] }) } as unknown as TreeSitterClient;

/** The scene calls the measure needs; `NativeScene` has them but is not exported as a type. */
interface Scene {
  measureSnapshot(root: Renderable): number;
  getLayout(node: Renderable, rawYoga?: boolean): { top: number; height: number };
}

/** A measuring markdown, alive between `open()` and `close()`. */
export class ChunkMeasurer {
  private readonly scene: Scene;
  private readonly box: BoxRenderable;
  private readonly md: MarkdownRenderable;
  private readonly seen = new WeakMap<Renderable, { kind: string; level: number; text: string; raw: string }>();
  private closed = false;

  constructor(o: MeasureOptions) {
    this.scene = (o.renderer as unknown as { nativeScene: Scene }).nativeScene;
    this.box = new BoxRenderable(o.renderer, { width: o.width, flexDirection: "column", flexShrink: 0 });
    const record = o.renderBlock;
    this.md = new MarkdownRenderable(o.renderer, {
      content: "",
      syntaxStyle: o.style,
      conceal: o.conceal,
      fg: o.fg,
      paddingX: o.paddingX,
      // a code block is as tall unhighlighted: skip the highlighter, which would work on text that is gone a moment later
      treeSitterClient: NO_HIGHLIGHT,
      renderBlock: (block, ctx) => {
        const shown = record?.(block, ctx) ?? ctx.defaultRender();
        // copied now: the core keeps a block's renderable (and does not call this again) while its text is unchanged
        if (shown) this.seen.set(shown, { kind: block.kind, level: block.level ?? 1, text: block.text, raw: block.raw });
        return shown;
      },
    });
    this.box.add(this.md);
  }

  /** A renderable's row inside the markdown: the tops of it and of each parent up to the markdown. */
  private rowOf(r: Renderable): number {
    let row = 0;
    for (let n: Renderable | null = r; n && n !== this.md; n = n.parent as Renderable | null) row += this.scene.getLayout(n, true).top;
    return row;
  }

  measure(src: string, blocks = false): Measured {
    if (this.closed) throw new Error("measurer closed");
    this.md.content = src;
    const rows = this.scene.measureSnapshot(this.box);
    const headings: ChunkHeading[] = [];
    const out: ChunkBlock[] = [];
    for (const b of this.md.blocks) {
      const r = b.renderable;
      const seen = r ? this.seen.get(r) : undefined;
      if (!r || !seen) continue;
      const row = seen.kind === "heading" || blocks ? this.rowOf(r) : 0;
      if (seen.kind === "heading" && b.kind === "heading") headings.push({ row, level: seen.level, text: seen.text });
      if (blocks) out.push({ row, raw: seen.raw });
    }
    return blocks ? { rows, headings, blocks: out } : { rows, headings };
  }

  close(): void {
    if (this.closed) return;
    this.closed = true;
    this.md.content = "";
    this.box.destroy();
  }
}

/** Rows of a page cut into chunks: where each starts and which chunks a row window touches. */
export class PageLayout {
  /** `starts[i]` is the first row of chunk i; `starts[n]` is the page's height plus a gap (a sentinel). */
  readonly starts: number[];
  readonly total: number;

  constructor(readonly rows: readonly number[]) {
    this.starts = new Array(rows.length + 1);
    let at = 0;
    for (let i = 0; i < rows.length; i++) {
      this.starts[i] = at;
      at += (rows[i] as number) + BLOCK_GAP;
    }
    this.starts[rows.length] = at;
    this.total = Math.max(0, at - BLOCK_GAP);
  }

  get count(): number {
    return this.rows.length;
  }

  /** The chunk that holds row `r` (the one before it when `r` falls in a gap). Clamped to the first and last. */
  chunkAt(r: number): number {
    let lo = 0;
    let hi = this.rows.length - 1;
    while (lo < hi) {
      const mid = (lo + hi + 1) >> 1;
      if ((this.starts[mid] as number) <= r) lo = mid;
      else hi = mid - 1;
    }
    return lo;
  }

  /** The chunks that touch rows [from, to], inclusive. */
  window(from: number, to: number): [number, number] {
    return [this.chunkAt(Math.max(0, from)), this.chunkAt(Math.max(0, to))];
  }

  /** Rows above chunk `i` (its gap included), and rows below chunk `j` through the end of the page. */
  above(i: number): number {
    return this.starts[i] as number;
  }

  below(j: number): number {
    return Math.max(0, this.total - ((this.starts[j] as number) + (this.rows[j] as number)));
  }
}

/** A measured page: its chunks, their heights, and lookups that read a chunk's blocks only when asked. */
export class Page {
  readonly layout: PageLayout;
  private readonly blockCache = new Map<number, ChunkBlock[]>();
  private measurer: ChunkMeasurer | null = null;

  constructor(
    readonly chunks: readonly string[],
    private readonly measured: readonly Measured[],
    private readonly opt: MeasureOptions,
  ) {
    this.layout = new PageLayout(measured.map((m) => m.rows));
  }

  /** Every top-level heading in reading order, with the row of the page it sits on. */
  headings(): { level: number; text: string; row: number }[] {
    const out: { level: number; text: string; row: number }[] = [];
    this.measured.forEach((m, i) => {
      for (const h of m.headings) out.push({ level: h.level, text: h.text, row: this.layout.above(i) + h.row });
    });
    return out;
  }

  /** The blocks of chunk `i` the viewer's renderBlock saw, with their rows inside it (measured on first use). */
  blocks(i: number): ChunkBlock[] {
    let b = this.blockCache.get(i);
    if (!b) {
      this.measurer ??= new ChunkMeasurer(this.opt);
      b = this.measurer.measure(this.chunks[i] as string, true).blocks ?? [];
      this.blockCache.set(i, b);
    }
    return b;
  }

  /** Frees the measuring renderable a lookup opened. Call after a search or a link jump. */
  release(): void {
    this.measurer?.close();
    this.measurer = null;
  }

  /** Rows (from the page top) of every block whose source `test` accepts; `near` prefilters chunks by their source. */
  find(near: (chunk: string) => boolean, test: (raw: string) => boolean): number[] {
    const out: number[] = [];
    try {
      this.chunks.forEach((c, i) => {
        if (!near(c)) return;
        for (const b of this.blocks(i)) if (test(b.raw)) out.push(this.layout.above(i) + b.row);
      });
    } finally {
      this.release();
    }
    return out;
  }
}

/**
 * Measures every chunk of a page. `cache` holds the measurements of chunks already seen with these options (a page
 * that changes a little re-measures only what changed); clear it when the options change.
 */
export function measurePage(chunks: readonly string[], opt: MeasureOptions, cache: Map<string, Measured>): Page {
  let m: ChunkMeasurer | null = null;
  try {
    const measured = chunks.map((c) => {
      let r = cache.get(c);
      if (!r) {
        m ??= new ChunkMeasurer(opt);
        r = m.measure(c);
        cache.set(c, r);
      }
      return r;
    });
    // only this page's chunks stay: a page edited keystroke by keystroke must not collect every version
    const live = new Set(chunks);
    for (const k of cache.keys()) if (!live.has(k)) cache.delete(k);
    return new Page(chunks, measured, opt);
  } finally {
    (m as ChunkMeasurer | null)?.close();
  }
}
