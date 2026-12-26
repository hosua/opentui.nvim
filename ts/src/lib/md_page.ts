// The page behind the markdown reader (lib/mdreader.tsx), without a renderer: the chunks laid out so far, the rows they
// take, the characters and links on them, and a search that runs in short slices. Everything here can stop at any point
// and go on later, so a huge file never holds up a key press. Rows count from the top of the page.
import type { Chunk } from "./md_chunks.ts";
import { type Cell, type ChunkText, cellsOn, pieces, type Run, type Span, type TextLink } from "./md_text.ts";

/** The rows between two top-level blocks. */
const BLOCK_GAP = 1;

/** A place in the text that means the same at any window width: a character of a run of a chunk. */
export interface Place {
  chunk: number;
  run: number;
  at: number;
  /** On an empty row: how many rows it is below that character. */
  below?: number;
}

/** A stretch of the page: a search match or a link. */
export interface Hit extends Span {
  chunk: number;
}
export interface PageLink extends TextLink {
  chunk: number;
}

/** A piece of a stretch as drawn: page rows. */
export interface Piece {
  row: number;
  col: number;
  text: string;
}

const before = (a: Place, b: Place): number => a.chunk - b.chunk || a.run - b.run || a.at - b.at;

/** The chunks laid out so far, in order. Chunks are added at the end until all are there. */
export class TextPage {
  readonly texts: ChunkText[] = [];
  /** The first row of each chunk. */
  readonly starts: number[] = [];
  /** How many links the chunks before each one have. */
  private readonly linksBefore: number[] = [];
  /** Rows of the chunks laid out so far. */
  total = 0;
  links = 0;

  constructor(readonly chunks: readonly Chunk[]) {}

  get count(): number {
    return this.texts.length;
  }
  get complete(): boolean {
    return this.texts.length >= this.chunks.length;
  }

  push(t: ChunkText): void {
    const i = this.texts.length;
    const gap = i === 0 || this.chunks[i]?.tight ? 0 : BLOCK_GAP;
    this.starts.push(this.total + gap);
    this.linksBefore.push(this.links);
    this.texts.push(t);
    this.total += gap + t.rows;
    this.links += t.links.length;
  }

  /** The chunk that holds `row` (the one above it when the row is between two). */
  chunkAt(row: number): number {
    let lo = 0;
    let hi = Math.max(0, this.count - 1);
    while (lo < hi) {
      const mid = (lo + hi + 1) >> 1;
      if ((this.starts[mid] as number) <= row) lo = mid;
      else hi = mid - 1;
    }
    return lo;
  }

  /** The characters on a row of the page. */
  cells(row: number): (Cell & { chunk: number })[] {
    const chunk = this.chunkAt(row);
    const t = this.texts[chunk];
    return t ? cellsOn(t, row - (this.starts[chunk] as number)).map((c) => ({ ...c, chunk })) : [];
  }

  /** Where a stretch is drawn, one piece per row. */
  pieces(s: Hit): Piece[] {
    const run = this.texts[s.chunk]?.runs[s.run];
    if (!run) return [];
    const top = this.starts[s.chunk] as number;
    return pieces(run, s.start, s.end).map((p) => ({ ...p, row: p.row + top }));
  }

  /** The place of the character at (row, col); on an empty row, the end of the text above it. */
  placeAt(row: number, col: number): Place {
    const on = this.cells(row);
    const cell = on.findLast((c) => c.col <= col) ?? on[0];
    if (cell) return { chunk: cell.chunk, run: cell.run, at: cell.at };
    const chunk = this.chunkAt(row);
    const t = this.texts[chunk];
    const rel = row - (this.starts[chunk] ?? 0);
    const run = t ? t.runs.findLastIndex((r) => r.row <= rel) : -1;
    if (!t || run < 0) return { chunk, run: 0, at: -1 };
    const { text, starts, row: first } = t.runs[run] as Run;
    return { chunk, run, at: text.length, below: rel - (first + starts.length - 1) };
  }

  /** The row and column of a place, or nothing when its chunk is not laid out yet. */
  locate(p: Place): { row: number; col: number } | undefined {
    const t = this.texts[p.chunk];
    if (!t) return this.complete ? { row: Math.max(0, this.total - 1), col: 0 } : undefined;
    const top = this.starts[p.chunk] as number;
    const run = t.runs[Math.min(p.run, t.runs.length - 1)];
    if (!run) return { row: top, col: 0 };
    const at = Math.max(0, Math.min(p.at, run.text.length - 1));
    const first = pieces(run, at, at + 1)[0];
    const row = first ? first.row + top : top + run.row;
    if (p.below && this.cells(row + p.below).length === 0) return { row: Math.min(row + p.below, this.total - 1), col: 0 };
    return { row, col: first?.col ?? run.cols[0] ?? 0 };
  }

  /** The link under a place, if any. */
  linkAt(p: Place): PageLink | undefined {
    const l = this.texts[p.chunk]?.links.find((x) => x.run === p.run && x.start <= p.at && p.at < x.end);
    return l && { ...l, chunk: p.chunk };
  }

  /** The number of a link on the page, from 1. */
  linkNumber(l: PageLink): number {
    const list = this.texts[l.chunk]?.links ?? [];
    return (this.linksBefore[l.chunk] ?? 0) + list.findIndex((x) => x.run === l.run && x.start === l.start) + 1;
  }

  private linkFrom(chunk: number, dir: 1 | -1, ok: (l: PageLink) => boolean): PageLink | undefined {
    for (let i = chunk; i >= 0 && i < this.count; i += dir) {
      const list = (this.texts[i] as ChunkText).links;
      const found = dir === 1 ? list.find((l) => ok({ ...l, chunk: i })) : list.findLast((l) => ok({ ...l, chunk: i }));
      if (found) return { ...found, chunk: i };
    }
  }

  /** The next (1) or previous (-1) link from a place, going round at the ends of the page. */
  stepLink(from: Place, dir: 1 | -1): PageLink | undefined {
    const past = (l: PageLink) => dir * before({ chunk: l.chunk, run: l.run, at: l.start }, from) > 0;
    // a place inside a link is past its start: going back from there means the link before it
    const inside = this.linkAt(from);
    const other = (l: PageLink) => past(l) && !(inside && l.chunk === inside.chunk && l.run === inside.run && l.start === inside.start);
    return this.linkFrom(from.chunk, dir, other) ?? this.linkFrom(dir === 1 ? 0 : this.count - 1, dir, () => true);
  }

  /** The link closest to (row, col), by rows and then columns. The one below wins a tie. */
  nearestLink(row: number, col: number): PageLink | undefined {
    const here = this.placeAt(row, col);
    const near = [this.linkFrom(here.chunk, 1, (l) => this.after(l, here)), this.linkFrom(here.chunk, -1, (l) => !this.after(l, here))];
    let best: { l: PageLink; d: number } | undefined;
    for (const l of near) {
      if (!l) continue;
      const d = this.distance(l, row, col);
      if (!best || d < best.d) best = { l, d };
    }
    return best?.l;
  }

  private after(l: PageLink, p: Place): boolean {
    return before({ chunk: l.chunk, run: l.run, at: l.start }, p) >= 0;
  }

  /** How far a stretch is from (row, col): rows first, columns break a tie. */
  distance(s: Hit, row: number, col: number): number {
    let best = Number.POSITIVE_INFINITY;
    for (const p of this.pieces(s)) best = Math.min(best, Math.abs(p.row - row) + Math.min(0.99, Math.abs(p.col - col) / 10000));
    return best;
  }

  /** The row of a heading (`#its-name`) or of an HTML `id`. Undefined when it is not on the part laid out so far. */
  anchor(name: string): number | undefined {
    let want = name;
    try {
      want = decodeURIComponent(name);
    } catch {
      // a stray % is part of the name
    }
    const slug = want.toLowerCase();
    // makers of contents lists disagree about repeated dashes and punctuation: a second look ignores both
    const loose = (s: string) => s.replace(/[^\p{L}\p{N}]+/gu, "-").replace(/^-|-$/g, "");
    const seen = new Map<string, number>();
    let near: number | undefined;
    for (let i = 0; i < this.count; i++) {
      const t = this.texts[i] as ChunkText;
      const top = this.starts[i] as number;
      for (const x of t.ids) if (x.id === want) return top + x.row;
      for (const h of t.headings) {
        const n = seen.get(h.slug) ?? 0;
        seen.set(h.slug, n + 1);
        if ((n === 0 ? h.slug : `${h.slug}-${n}`) === slug) return top + h.row;
        if (near === undefined && loose(h.slug) !== "" && loose(h.slug) === loose(slug)) near = top + h.row;
      }
    }
    return this.complete ? near : undefined;
  }

  /** Every heading laid out so far, with its page row. */
  *headings(): Generator<{ slug: string; row: number }> {
    for (let i = 0; i < this.count; i++)
      for (const h of (this.texts[i] as ChunkText).headings) yield { slug: h.slug, row: (this.starts[i] as number) + h.row };
  }

  /** The row of the nth (from 0) heading called `slug`. */
  named(slug: string, nth: number): number | undefined {
    for (const h of this.headings()) if (h.slug === slug && nth-- === 0) return h.row;
  }

  /** The row of the n-th heading directly on the page. */
  headingRow(n: number): number | undefined {
    let left = n;
    for (let i = 0; i < this.count; i++)
      for (const h of (this.texts[i] as ChunkText).headings) if (h.top && left-- === 0) return (this.starts[i] as number) + h.row;
  }
}

const smart = (q: string) => (q === q.toLowerCase() ? "gi" : "g");

/** A search over a page that may still be growing. `step` works until its time is up; ask again until `complete`. */
export class Finder {
  private readonly re: RegExp;
  /** Matches per chunk; undefined where the search has not been. */
  private readonly counts: (number | undefined)[] = [];
  private up: number;
  private down: number;
  total = 0;
  /** The match closest to where the search began, once it is certain. */
  nearest: Hit | undefined;
  /** Whether `nearest` is decided (it stays undefined when nothing matches). */
  settled = false;
  private best: { hit: Hit; d: number } | undefined;
  private cache: { chunk: number; hits: Hit[] } | undefined;

  /**
   * `origin` is where the user is looking. `narrows` is a search whose query this one begins with: chunks it
   * found nothing in are skipped.
   */
  constructor(
    readonly page: TextPage,
    readonly query: string,
    private readonly origin: { row: number; col: number },
    private readonly narrows?: Finder,
  ) {
    this.re = new RegExp(query.replace(/[\\^$.*+?()[\]{}|]/g, "\\$&"), smart(query));
    this.down = page.chunkAt(origin.row);
    this.up = this.down - 1;
  }

  get complete(): boolean {
    return this.up < 0 && this.page.complete && this.down >= this.page.count;
  }

  /** The matches of one chunk, in reading order. */
  hits(chunk: number): Hit[] {
    if (this.cache?.chunk === chunk) return this.cache.hits;
    const hits: Hit[] = [];
    this.page.texts[chunk]?.runs.forEach((r, run) => {
      for (const m of r.text.matchAll(this.re)) hits.push({ chunk, run, start: m.index, end: m.index + m[0].length });
    });
    this.cache = { chunk, hits };
    return hits;
  }

  private scan(chunk: number): void {
    const skip = this.narrows?.counts[chunk] === 0;
    const hits = skip ? [] : this.hits(chunk);
    this.counts[chunk] = hits.length;
    this.total += hits.length;
    if (this.settled || hits.length === 0) return;
    // only the matches around the origin can be the closest: with many in a chunk, a binary search finds them
    const row = this.origin.row;
    let lo = 0;
    let hi = hits.length;
    while (lo < hi) {
      const mid = (lo + hi) >> 1;
      if ((this.page.pieces(hits[mid] as Hit)[0]?.row ?? 0) < row) lo = mid + 1;
      else hi = mid;
    }
    for (let i = Math.max(0, lo - 8); i < Math.min(hits.length, lo + 64); i++) {
      const hit = hits[i] as Hit;
      const d = this.page.distance(hit, this.origin.row, this.origin.col);
      if (!this.best || d < this.best.d || (d === this.best.d && hit.chunk > this.best.hit.chunk)) this.best = { hit, d };
    }
  }

  /** Works for about `ms` milliseconds. Returns whether it did anything. */
  step(ms: number, now: () => number = () => performance.now()): boolean {
    const until = now() + ms;
    const { page } = this;
    let worked = false;
    while (!this.complete) {
      const canDown = this.down < page.count;
      const canUp = this.up >= 0;
      const below = canDown ? Math.max(0, (page.starts[this.down] as number) - this.origin.row) : Math.max(0, page.total - this.origin.row);
      const above = canUp
        ? Math.max(0, this.origin.row - ((page.starts[this.up] as number) + (page.texts[this.up] as ChunkText).rows - 1))
        : Number.POSITIVE_INFINITY;
      if (!this.settled && this.best && this.best.d < Math.min(below, above)) this.settle();
      if (!canDown && !canUp) break;
      if (canDown && (!canUp || below <= above)) this.scan(this.down++);
      else this.scan(this.up--);
      worked = true;
      if (now() >= until) break;
    }
    if (this.complete && !this.settled) this.settle();
    return worked;
  }

  private settle(): void {
    this.settled = true;
    this.nearest = this.best?.hit;
  }

  /**
   * The next (1) or previous (-1) match from a place, going round at the ends. `"wait"`: the search has not been where
   * the answer is yet.
   */
  next(from: Place, dir: 1 | -1): Hit | "wait" | undefined {
    if (this.complete && this.total === 0) return undefined;
    const n = this.page.count;
    const past = (h: Hit) => dir * before({ chunk: h.chunk, run: h.run, at: h.start }, from) > 0;
    const pick = (list: Hit[]) => (dir === 1 ? list[0] : list.at(-1));
    for (let i = from.chunk; i >= 0 && i < n; i += dir) {
      const c = this.counts[i];
      if (c === undefined) return "wait";
      if (c === 0) continue;
      const hit = pick(i === from.chunk ? this.hits(i).filter(past) : this.hits(i));
      if (hit) return hit;
    }
    if (!this.complete) return "wait";
    for (let i = dir === 1 ? 0 : n - 1; i >= 0 && i < n; i += dir) if (this.counts[i]) return pick(this.hits(i));
  }

  /** How many matches start at or before a place: the `3` of `3/17`. Undefined until everything above was searched. */
  number(at: Place): number | undefined {
    if (this.up >= 0) return undefined;
    let n = 0;
    for (let i = 0; i < at.chunk; i++) {
      const c = this.counts[i];
      if (c === undefined) return undefined;
      n += c;
    }
    if (this.counts[at.chunk] === undefined) return undefined;
    return n + this.hits(at.chunk).filter((h) => before({ chunk: h.chunk, run: h.run, at: h.start }, at) <= 0).length;
  }
}
