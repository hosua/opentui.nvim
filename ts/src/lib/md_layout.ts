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
import type { Chunk } from "./md_chunks.ts";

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
  /** Every block the viewer's renderBlock saw, in reading order: what search and link lookups read. */
  blocks: ChunkBlock[];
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

  measure(src: string): Measured {
    if (this.closed) throw new Error("measurer closed");
    this.md.content = src;
    const rows = this.scene.measureSnapshot(this.box);
    const headings: ChunkHeading[] = [];
    const out: ChunkBlock[] = [];
    for (const b of this.md.blocks) {
      const r = b.renderable;
      const seen = r ? this.seen.get(r) : undefined;
      if (!r || !seen) continue;
      const row = this.rowOf(r);
      if (seen.kind === "heading" && b.kind === "heading") headings.push({ row, level: seen.level, text: seen.text });
      out.push({ row, raw: seen.raw });
    }
    return { rows, headings, blocks: out };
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
  /** `starts[i]` is the first row of chunk i. */
  readonly starts: number[];
  readonly total: number;

  /** `rows[i]` is chunk i's height; `gaps[i]` the empty rows between chunk i-1 and chunk i (0 when it goes on with a list). */
  constructor(
    readonly rows: readonly number[],
    readonly gaps: readonly number[] = rows.map((_, i) => (i === 0 ? 0 : BLOCK_GAP)),
  ) {
    this.starts = new Array(rows.length);
    let at = 0;
    for (let i = 0; i < rows.length; i++) {
      at += gaps[i] ?? 0;
      this.starts[i] = at;
      at += rows[i] as number;
    }
    this.total = at;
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

  /** Rows above chunk `i` (its gap included): what an empty box before it must be so the chunk lands where it belongs. */
  above(i: number): number {
    return this.starts[i] as number;
  }

  /** Rows below chunk `j`'s last row, through the end of the page. */
  below(j: number): number {
    return Math.max(0, this.total - ((this.starts[j] as number) + (this.rows[j] as number)));
  }
}

/** Characters of source measured between two forced collections (docs/memory.md has the numbers). */
const GC_EVERY = 8 * 1024;
/** A full collection now (Bun only; a no-op elsewhere). */
export const collect = () => (globalThis as { Bun?: { gc(sync: boolean): void } }).Bun?.gc(true);

/** A measured page: its chunks, their heights, and lookups over the blocks they hold. */
export class Page {
  readonly layout: PageLayout;

  constructor(
    readonly chunks: readonly Chunk[],
    private readonly measured: readonly Measured[],
  ) {
    this.layout = new PageLayout(
      measured.map((m) => m.rows),
      chunks.map((c, i) => (i === 0 || c.tight ? 0 : BLOCK_GAP)),
    );
  }

  /** Every top-level heading in reading order, with the row of the page it sits on. */
  headings(): { level: number; text: string; row: number }[] {
    const out: { level: number; text: string; row: number }[] = [];
    this.measured.forEach((m, i) => {
      for (const h of m.headings) out.push({ level: h.level, text: h.text, row: this.layout.above(i) + h.row });
    });
    return out;
  }

  /** Rows (from the page top), in reading order, of every block whose source `test` accepts; `near` skips chunks by their source. */
  find(near: (chunk: string) => boolean, test: (raw: string) => boolean): number[] {
    const out: number[] = [];
    this.chunks.forEach((c, i) => {
      if (!near(c.src)) return;
      for (const b of (this.measured[i] as Measured).blocks) if (test(b.raw)) out.push(this.layout.above(i) + b.row);
    });
    return out;
  }
}

/**
 * Measures every chunk of a page. `cache` holds the measurements of chunks already seen with these options (a page
 * that changes a little re-measures only what changed); clear it when the options change.
 */
export function measurePage(chunks: readonly Chunk[], opt: MeasureOptions, cache: Map<string, Measured>): Page {
  let m: ChunkMeasurer | null = null;
  let since = 0;
  try {
    const measured = chunks.map(({ src: c }) => {
      let r = cache.get(c);
      if (!r) {
        m ??= new ChunkMeasurer(opt);
        r = m.measure(c);
        cache.set(c, r);
        // every chunk leaves its renderables and strings behind as garbage; on a big page that is hundreds of MB
        // before the collector gets to run, so collect as the page is measured
        since += c.length;
        if (since >= GC_EVERY) {
          since = 0;
          collect();
        }
      }
      return r;
    });
    // only this page's chunks stay: a page edited keystroke by keystroke must not collect every version
    const live = new Set(chunks.map((c) => c.src));
    for (const k of cache.keys()) if (!live.has(k)) cache.delete(k);
    return new Page(chunks, measured);
  } finally {
    (m as ChunkMeasurer | null)?.close();
    // the last chunks' garbage and the measurer itself, before the page is drawn on top of them
    if (since > 0) collect();
  }
}

/**
 * Whether `e` is the native "output is busy" refusal: the scene cannot be measured while the last frame is still
 * being written to the terminal (statuses OutputBusy -13, FrameBusy -27, OutputBackpressure -11). It passes in
 * milliseconds; the caller measures again then.
 */
export function isBusy(e: unknown): boolean {
  const status = (e as { status?: unknown } | null)?.status;
  if (status === -13 || status === -27 || status === -11) return true;
  return e instanceof Error && /OutputBusy|FrameBusy|OutputBackpressure/.test(e.message);
}

/** `measurePage`, or `null` while the renderer is busy writing a frame (what it measured so far stays in `cache`). */
export function tryMeasurePage(chunks: readonly Chunk[], opt: MeasureOptions, cache: Map<string, Measured>): Page | null {
  try {
    return measurePage(chunks, opt, cache);
  } catch (e) {
    if (isBusy(e)) return null;
    throw e;
  }
}
