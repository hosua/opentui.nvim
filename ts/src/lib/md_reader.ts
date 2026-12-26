// The markdown reader as a state machine: a cursor over the text of the page, vim's motions, a search of its own, links
// and a jump list. Keys go in with `key`, slow work (laying the page out, counting matches) runs in `work`, a few
// milliseconds at a time. No renderer in here: lib/mdreader.tsx draws it.
import type { PriorityItem } from "./legend.ts";
import { type Chunk, splitMarkdown } from "./md_chunks.ts";
import { Finder, type Hit, type PageLink, type Place, TextPage } from "./md_page.ts";
import type { Cell, ChunkText } from "./md_text.ts";

/** Where the reader is, in a form that survives a resize: hand it back as `start` to return there. */
export interface ReaderPlace extends Place {
  /** Rows of the window above the cursor. */
  above: number;
}

/** Where a page opens: a place it was left at, the n-th heading directly on the page (-1: the top), or an anchor. */
export type ReaderStart = { place: ReaderPlace } | { heading: number } | { anchor: string };

export interface SearchState {
  /** The query being typed (`typing`) or the locked one. */
  query: string;
  typing: boolean;
  /** The match the cursor is on or last passed, from 1; undefined while that is still being counted. */
  at: number | undefined;
  total: number;
  /** False while the page is still being searched: `total` is what was found so far. */
  complete: boolean;
}

export type ReaderAction = { quit: true } | { link: PageLink } | { back: true } | null;

/** Lays out one chunk, or returns null when that cannot be done right now. */
export type Measure = (src: string) => ChunkText | null;

/** `jump`: C-o comes back from there. `under`: rows below the n-th heading of a name, `place` when it is gone. */
type Goal = ({ place: ReaderPlace } | { heading: number } | { anchor: string; jump?: boolean }) & { under?: Under };
interface Under {
  slug: string;
  nth: number;
  below: number;
}
const WORD = /[\p{L}\p{N}_]/u;

export class Reader {
  page: TextPage;
  /** The first row in view, and the cursor. */
  top = 0;
  row = 0;
  col = 0;
  /** Rows in view. */
  height = 1;
  /** A message for the status line; the next key clears it. */
  note = "";
  private want = 0;
  private count = "";
  private pending = "";
  private typing = false;
  private input = "";
  private query = "";
  private finder: Finder | undefined;
  /** What to go back to when the prompt is cancelled. */
  private saved: { top: number; row: number; col: number; query: string; finder: Finder | undefined } | undefined;
  /** The cursor goes to the closest match once it is known. */
  private seeking = false;
  /** An n or N that waits for the search to get there. */
  private step: 1 | -1 | undefined;
  private goal: Goal | undefined;
  private jumps: ReaderPlace[] = [];
  private known = new Map<string, ChunkText>();

  constructor(
    content: string,
    private measure: Measure,
    start?: ReaderStart,
  ) {
    this.page = new TextPage(splitMarkdown(content));
    this.goal = start && { ...start };
  }

  /** The page's text changed (or, with `start`, another page): the parts that stayed are not laid out again. */
  load(content: string, start?: ReaderStart): void {
    this.goal = start ? { ...start } : { place: this.place(), under: this.under() };
    this.restart(splitMarkdown(content));
    if (start) {
      this.jumps = [];
      this.query = "";
      this.finder = undefined;
      this.typing = false;
      this.saved = undefined;
      this.top = this.row = this.col = this.want = 0;
    }
  }

  /** The window has another width: everything is laid out again and the cursor stays on its character. */
  reflow(measure: Measure): void {
    this.measure = measure;
    this.goal ??= { place: this.place() };
    this.page.texts.length = 0;
    this.known.clear();
    this.restart(this.page.chunks);
  }

  private restart(chunks: readonly Chunk[]): void {
    this.known = new Map(this.page.texts.map((t, i) => [(this.page.chunks[i] as Chunk).src, t]));
    this.page = new TextPage(chunks);
    if (this.finder) this.finder = new Finder(this.page, this.finder.query, { row: 0, col: 0 });
    this.seeking = false;
    this.step = undefined;
  }

  resize(height: number): void {
    this.height = Math.max(1, height);
    this.show();
  }

  /** Whether there is something left to do in `work`. */
  get busy(): boolean {
    return !this.page.complete || (this.finder !== undefined && !this.finder.complete) || this.goal !== undefined;
  }
  /** Going somewhere the page is not laid out to yet. */
  get looking(): boolean {
    return this.goal !== undefined || this.step !== undefined;
  }

  /** Works for about `ms` milliseconds. Returns false when the layout had to stop for now (try again a little later). */
  work(ms: number, now: () => number = () => performance.now()): boolean {
    const until = now() + ms;
    const { page } = this;
    let ok = true;
    // the page comes first while something waits for it, else the two take turns
    const slice = this.finder && !this.finder.complete ? ms / 2 : ms;
    while (!page.complete) {
      const src = (page.chunks[page.count] as Chunk).src;
      const t = this.known.get(src) ?? this.measure(src);
      if (!t) {
        ok = false;
        break;
      }
      page.push(t);
      if (now() >= until - ms + slice) break;
    }
    if (page.complete && this.known.size > 0) this.known = new Map();
    // the cursor starts on the first character
    if (this.col === 0 && page.count > 0) this.moveTo(this.row, 0);
    this.reach();
    if (this.finder && !this.finder.complete) this.finder.step(Math.max(1, until - now()), now);
    this.follow();
    return ok;
  }

  /** Goes where the reader was asked to go, once that part of the page is there. */
  private reach(): void {
    const g = this.goal;
    if (!g) return;
    const { page } = this;
    if (this.page.complete && this.page.count === 0) {
      this.goal = undefined;
      return;
    }
    if ("place" in g) {
      const head = g.under && page.named(g.under.slug, g.under.nth);
      if (g.under && head === undefined && !page.complete) return;
      const at =
        head === undefined ? page.locate(g.place) : { row: Math.min(head + (g.under as Under).below, page.total - 1), col: this.want };
      // the rows below are needed too, or the view would stop short
      if (!at || (!page.complete && page.total < at.row + this.height)) return;
      this.goal = undefined;
      this.moveTo(at.row, at.col);
      this.lookFrom(at.row - g.place.above);
      return;
    }
    const row = "anchor" in g ? page.anchor(g.anchor) : g.heading < 0 ? 0 : page.headingRow(g.heading);
    if (row === undefined) {
      if (!page.complete) return;
      this.goal = undefined;
      if ("anchor" in g) this.note = `No heading for #${g.anchor}`;
      return;
    }
    if (!page.complete && page.total < row + this.height) return;
    this.goal = undefined;
    if ("anchor" in g && g.jump) this.remember();
    this.moveTo(row, 0);
    this.lookFrom(row);
  }

  /** Takes the cursor to what the search found, when something waits for it. */
  private follow(): void {
    const f = this.finder;
    if (!f) return;
    if (this.seeking && f.settled) {
      this.seeking = false;
      if (f.nearest) this.toHit(f.nearest);
      else if (this.saved) this.restore(this.saved);
    }
    if (this.step !== undefined) {
      const hit = f.next(this.here(), this.step);
      if (hit === "wait") return;
      this.step = undefined;
      if (hit) this.toHit(hit);
    }
  }

  // ---------------------------------------------------------------- the cursor

  /** The place of the cursor. */
  here(): Place {
    return this.page.placeAt(this.row, this.col);
  }
  place(): ReaderPlace {
    // still on the way to a place: that is where the reader is
    if (this.goal && "place" in this.goal) return this.goal.place;
    return { ...this.here(), above: this.row - this.top };
  }
  /** The character under the cursor, if the row has any. */
  cell(): Cell | undefined {
    const on = this.page.cells(this.row);
    return on.findLast((c) => c.col <= this.col) ?? on[0];
  }
  /** The link under the cursor. */
  link(): PageLink | undefined {
    return this.page.linkAt(this.here());
  }

  private get last(): number {
    return Math.max(0, this.page.total - 1);
  }
  private get maxTop(): number {
    return Math.max(0, this.page.total - this.height);
  }

  /** Puts the cursor on `row`, on the character nearest to `col`. */
  private moveTo(row: number, col: number, keep = false): void {
    this.row = Math.max(0, Math.min(row, this.last));
    if (!keep) this.want = col;
    const on = this.page.cells(this.row);
    this.col = (on.findLast((c) => c.col <= col) ?? on[0])?.col ?? 1;
    if (!keep && on.length > 0) this.want = Math.max(this.col, col);
  }
  /** Scrolls so the cursor is in view, a few rows from the edge; a far jump puts it in the middle. */
  private show(): void {
    const off = Math.min(3, Math.floor((this.height - 1) / 2));
    if (this.row < this.top - this.height || this.row >= this.top + 2 * this.height) this.top = this.row - Math.floor(this.height / 2);
    else if (this.row < this.top + off) this.top = this.row - off;
    else if (this.row > this.top + this.height - 1 - off) this.top = this.row - this.height + 1 + off;
    this.top = Math.max(0, Math.min(this.top, this.maxTop));
  }
  /** Makes `top` the first row in view, as far as the page goes. */
  private lookFrom(top: number): void {
    this.top = Math.max(0, Math.min(top, this.maxTop));
    if (this.row >= this.top + this.height) this.show();
  }
  private rows(n: number): void {
    this.moveTo(this.row + n, this.want, true);
    this.show();
  }
  /** Scrolls the view; the cursor comes along when it would leave it. */
  scroll(n: number): void {
    this.top = Math.max(0, Math.min(this.top + n, this.maxTop));
    const off = Math.min(3, Math.floor((this.height - 1) / 2));
    const lo = this.top === 0 ? 0 : this.top + off;
    const hi = this.top === this.maxTop ? this.last : this.top + this.height - 1 - off;
    if (this.row < lo || this.row > hi) this.moveTo(Math.max(lo, Math.min(this.row, hi)), this.want, true);
  }
  /** Puts the cursor where the mouse was pressed: a row of the view and a column. */
  click(y: number, x: number): void {
    if (this.typing) return;
    this.interrupt();
    this.moveTo(this.top + y, x);
    this.show();
  }
  private page_(n: number): void {
    this.top = Math.max(0, Math.min(this.top + n, this.maxTop));
    this.moveTo(this.row + n, this.want, true);
    this.show();
  }
  private side(n: number): void {
    const on = this.page.cells(this.row);
    if (on.length === 0) return;
    const i = on.findLastIndex((c) => c.col <= this.col);
    this.moveTo(this.row, (on[Math.max(0, Math.min(i + n, on.length - 1))] as Cell).col);
  }
  /** w, b and e: over words, going on to the next row with text. */
  private word(kind: "w" | "b" | "e"): void {
    const dir = kind === "b" ? -1 : 1;
    const type = (c: Cell | undefined) => (!c || /^\s*$/.test(c.ch) ? 0 : WORD.test(c.ch) ? 1 : 2);
    let row = this.row;
    let on = this.page.cells(row);
    let i = on.findLastIndex((c) => c.col <= this.col);
    if (kind === "w") {
      const t = type(on[i]);
      while (i < on.length && type(on[i]) === t && t !== 0) i++;
    } else i += dir;
    for (;;) {
      while (i >= 0 && i < on.length && type(on[i]) === 0) i += dir;
      if (i >= 0 && i < on.length) break;
      row += dir;
      if (row < 0 || row > this.last) return;
      on = this.page.cells(row);
      i = dir === 1 ? 0 : on.length - 1;
    }
    if (kind !== "w") while (type(on[i + dir]) === type(on[i])) i += dir;
    this.moveTo(row, (on[i] as Cell).col);
    this.show();
  }

  /** Puts the cursor on the start of a match or a link. */
  private toHit(h: Hit): void {
    const p = this.page.pieces(h);
    const first = p[0];
    if (!first) return;
    this.moveTo(first.row, first.col);
    this.show();
  }

  // ---------------------------------------------------------------- jumps

  private remember(): void {
    this.jumps.push(this.place());
    if (this.jumps.length > 100) this.jumps.shift();
  }
  get canBack(): boolean {
    return this.jumps.length > 0;
  }
  /** Goes to a heading or an HTML id of this page (`#name`, with or without the `#`). C-o comes back. */
  toAnchor(name: string): void {
    this.goal = { anchor: name.replace(/^#/, ""), jump: true };
    if (name === "#" || name === "") {
      this.goal = undefined;
      this.remember();
      this.moveTo(0, 0);
      this.show();
    }
    this.reach();
  }
  /** Goes to the n-th heading directly on the page, -1 for the top. */
  toHeading(n: number): void {
    this.goal = { heading: n };
    this.reach();
  }
  /** The heading the cursor is under and how far, so an edit above it does not move the reader. */
  private under(): Under | undefined {
    const seen = new Map<string, number>();
    let at: { slug: string; nth: number; row: number } | undefined;
    for (const h of this.page.headings()) {
      if (h.row > this.row) break;
      const nth = seen.get(h.slug) ?? 0;
      seen.set(h.slug, nth + 1);
      at = { slug: h.slug, nth, row: h.row };
    }
    return at && { slug: at.slug, nth: at.nth, below: this.row - at.row };
  }
  /** Drops whatever the reader was still on its way to: the user moved. */
  private interrupt(): void {
    this.goal = undefined;
    this.step = undefined;
    this.seeking = false;
    this.note = "";
  }

  // ---------------------------------------------------------------- the search

  search(): SearchState | undefined {
    const query = this.typing ? this.input : this.query;
    if (!this.typing && query === "") return undefined;
    const f = this.finder;
    if (!f || query === "") return { query, typing: this.typing, at: 0, total: 0, complete: true };
    // with the cursor above the first match, the first one is the one ahead
    const n = this.seeking ? undefined : f.number(this.here());
    return {
      query,
      typing: this.typing,
      at: n === undefined ? undefined : Math.max(n, Math.min(1, f.total)),
      total: f.total,
      complete: f.complete,
    };
  }
  /** The matches of the search on rows [from, to), for the highlight. */
  matches(from: number, to: number): Hit[] {
    const f = this.finder;
    if (!f || this.page.count === 0) return [];
    const out: Hit[] = [];
    const last = this.page.chunkAt(to - 1);
    for (let i = this.page.chunkAt(from); i <= last; i++) out.push(...f.hits(i));
    return out;
  }
  private restore(s: { top: number; row: number; col: number }): void {
    this.moveTo(s.row, s.col);
    this.lookFrom(s.top);
  }
  private type(input: string): void {
    const s = this.saved;
    if (!s) return;
    const old = this.finder;
    this.input = input;
    if (input === "") {
      this.finder = undefined;
      this.seeking = false;
      this.restore(s);
      return;
    }
    const narrows = old && old !== s.finder && input.startsWith(old.query) ? old : undefined;
    this.finder = new Finder(this.page, input, { row: s.row, col: s.col }, narrows);
    this.seeking = true;
    // most pages are searched whole in this time: the counter is right on the same frame
    this.finder.step(4);
    this.follow();
  }
  /** Text typed or pasted into the prompt. */
  insert(text: string): void {
    if (this.typing) this.type(this.input + text.replace(/\s*[\r\n]+\s*/g, " "));
  }
  private cancel(): void {
    const s = this.saved;
    this.typing = false;
    this.seeking = false;
    this.saved = undefined;
    if (!s) return;
    this.query = s.query;
    // the page may have been laid out anew behind the prompt
    this.finder = s.finder && s.finder.page !== this.page ? new Finder(this.page, s.query, { row: s.row, col: s.col }) : s.finder;
    this.restore(s);
  }
  private lock(): void {
    const s = this.saved;
    if (s) this.jumps.push({ ...this.page.placeAt(s.row, s.col), above: s.row - s.top });
    this.typing = false;
    this.query = this.input;
    this.saved = undefined;
  }
  private prompt(key: string): void {
    const { input } = this;
    if (key === "escape" || key === "C-c") this.cancel();
    else if (input === "" && (key === "return" || key === "backspace" || key === "C-h")) this.cancel();
    else if (key === "return") this.lock();
    else if (key === "backspace" || key === "C-h") this.type([...input].slice(0, -1).join(""));
    else if (key === "C-w") this.type(input.replace(/\S+\s*$/, ""));
    else if (key === "C-u") this.type("");
    else if (key === "space") this.type(`${input} `);
    else if ([...key].length === 1) this.type(input + key);
  }
  private again(dir: 1 | -1): void {
    if (this.query === "") return;
    this.step = dir;
    this.follow();
  }
  /** Tab during a search: the closest match, or the next one when the cursor is on a match already. */
  private tabMatch(dir: 1 | -1): void {
    const f = this.finder as Finder;
    const at = this.here();
    const on = f.hits(at.chunk).some((h) => h.run === at.run && h.start === at.at);
    if (on || dir === -1) {
      this.again(dir);
      return;
    }
    this.finder = new Finder(this.page, f.query, { row: this.row, col: this.col }, f);
    this.seeking = true;
    this.finder.step(4);
    this.follow();
  }

  // ---------------------------------------------------------------- keys

  key(key: string): ReaderAction {
    if (this.typing) {
      this.prompt(key);
      return null;
    }
    this.interrupt();
    const n = this.count === "" ? 1 : Math.min(Number(this.count), 1e9);
    const counted = this.count !== "";
    if (/^[1-9]$/.test(key) || (key === "0" && counted)) {
      this.count += key;
      return null;
    }
    this.count = "";
    if (this.pending === "g") {
      this.pending = "";
      if (key === "g") {
        this.remember();
        this.moveTo(counted ? n - 1 : 0, this.want, true);
        this.show();
      }
      return null;
    }
    const half = Math.max(1, Math.floor(this.height / 2));
    const full = Math.max(1, this.height - 2);
    const times = (f: () => void) => {
      for (let i = 0; i < Math.min(n, 1000); i++) f();
    };
    switch (key) {
      case "j":
      case "down":
        this.rows(n);
        break;
      case "k":
      case "up":
        this.rows(-n);
        break;
      case "h":
      case "left":
        this.side(-n);
        break;
      case "l":
      case "right":
        this.side(n);
        break;
      case "w":
      case "b":
      case "e":
        times(() => this.word(key));
        break;
      case "0":
      case "^":
        this.moveTo(this.row, 0);
        break;
      case "$":
        this.moveTo(this.row, 1e9);
        break;
      case "g":
        this.pending = "g";
        if (counted) this.count = String(n);
        break;
      case "home":
      case "G":
      case "end":
        this.remember();
        this.moveTo(counted ? n - 1 : key === "home" ? 0 : this.last, this.want, true);
        this.show();
        break;
      case "C-d":
      case "pagedown":
        this.page_(half * n);
        break;
      case "C-u":
      case "pageup":
        this.page_(-half * n);
        break;
      case "C-f":
        this.page_(full * n);
        break;
      case "C-b":
        this.page_(-full * n);
        break;
      case "C-e":
        this.scroll(n);
        break;
      case "C-y":
        this.scroll(-n);
        break;
      case "/":
        this.saved = { top: this.top, row: this.row, col: this.col, query: this.query, finder: this.finder };
        this.typing = true;
        this.input = "";
        this.finder = undefined;
        break;
      case "n":
        times(() => this.again(1));
        break;
      case "N":
        times(() => this.again(-1));
        break;
      case "tab":
      case "S-tab": {
        const dir = key === "tab" ? 1 : -1;
        if (this.query !== "" && this.finder && !(this.finder.complete && this.finder.total === 0)) {
          this.tabMatch(dir);
          break;
        }
        const link = this.link() || dir === -1 ? this.page.stepLink(this.here(), dir) : this.page.nearestLink(this.row, this.col);
        if (link) this.toHit(link);
        break;
      }
      case "return": {
        const link = this.link();
        return link ? { link } : null;
      }
      case "C-o": {
        const to = this.jumps.pop();
        if (!to) return { back: true };
        this.goal = { place: to };
        this.reach();
        break;
      }
      case "escape":
        if (counted) break;
        if (this.query === "") return { quit: true };
        this.query = "";
        this.finder = undefined;
        break;
      case "q":
        return { quit: true };
    }
    return null;
  }

  /** The keys that do something now. */
  legend(back = false): PriorityItem[] {
    if (this.typing)
      return [
        { key: "type", desc: "search", priority: 1 },
        { key: "enter", desc: "lock", priority: 1 },
        { key: "esc", desc: "cancel", priority: 0 },
      ];
    const searching = this.query !== "";
    const out: PriorityItem[] = [
      { key: "h j k l", desc: "move", priority: 2 },
      { key: "w b e 0 $", desc: "word, line", priority: 7 },
      { key: "gg G Home End", desc: "first, last", priority: 5 },
      { key: "^d ^u PgUp PgDn", desc: "half page", priority: 4 },
      { key: "^f ^b", desc: "page", priority: 6 },
      { key: "^e ^y", desc: "scroll", priority: 8 },
      { key: "1-9", desc: "count", priority: 9 },
      { key: "/", desc: "search", priority: 1 },
    ];
    if (searching) out.push({ key: "n N", desc: "next, previous", priority: 1 });
    if (searching || this.page.links > 0) out.push({ key: "tab/S-tab", desc: searching ? "match" : "link", priority: 1 });
    if (back || this.canBack) out.push({ key: "^o", desc: "back", priority: 3 });
    if (searching) out.push({ key: "esc", desc: "end search", priority: 1 });
    out.push({ key: searching ? "q" : "q/Esc", desc: "quit", priority: 0 });
    return out;
  }
}
