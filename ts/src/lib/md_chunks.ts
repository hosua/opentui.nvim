// Cuts a markdown document into chunks that can be parsed, measured and mounted on their own, so the viewer
// (lib/mdview.tsx) builds renderables only for the part of the page in view.
//
// A cut is made only where the parser could not tell the difference: before a line that starts a top-level block
// after a blank line (column 0, not a list item, not a link definition) and outside fenced code and raw HTML. Every
// chunk is then exactly the blocks the whole document has there, one row (the block gap) apart. Link reference
// definitions are the one thing blocks share across a cut: a chunk that uses a label defined elsewhere carries
// that definition at its end, where it draws nothing.

/** A fence's opening or closing line (up to 3 spaces of indent). */
const FENCE = /^ {0,3}(`{3,}|~{3,})(.*)$/;
/** A list item's marker: `-`, `*`, `+` or `1.` / `1)` followed by a space or the end of the line. */
const LIST_ITEM = /^(?:[-*+]|\d{1,9}[.)])(?:[ \t]|$)/;
/** A link reference definition on one line: `[label]: target`, also at the start of a list item or a quote. */
const DEFINITION = /^( {0,3}(?:(?:[-*+]|\d{1,9}[.)])[ \t]+|>[ \t]?)*)\[((?:[^\][\\]|\\.)+)\]:[ \t]*\S/;
/** Raw HTML blocks that run past blank lines, with the line that ends them. */
const RAW_HTML: [RegExp, RegExp][] = [
  [/^ {0,3}<(?:pre|script|style|textarea)(?:\s|>|$)/i, /<\/(?:pre|script|style|textarea)>/i],
  [/^ {0,3}<!--/, /-->/],
  [/^ {0,3}<\?/, /\?>/],
  [/^ {0,3}<![A-Za-z]/, />/],
  [/^ {0,3}<!\[CDATA\[/, /\]\]>/],
];
/** The labels a chunk's links can use: `[text][label]`, `[label][]` and `[label]`. */
const LABEL_USE = /\[((?:[^\][\\]|\\.)+)\](?:\[((?:[^\][\\]|\\.)*)\])?/g;

export interface ChunkOptions {
  /** Cut once a chunk holds this many source lines (at the next safe place). Default 40. */
  lines?: number;
  /** Cut once a chunk holds this many characters. Default 6000. */
  chars?: number;
}

const label = (s: string) => s.trim().replace(/\s+/g, " ").toLowerCase();

/** Whether `line` can begin a chunk: a top-level block that no earlier block can continue into. */
function opens(line: string): boolean {
  if (line === "" || line[0] === " " || line[0] === "\t") return false;
  if (LIST_ITEM.test(line)) return false;
  return !DEFINITION.test(line);
}

export interface Chunk {
  src: string;
  /** The chunk goes on with the bullet list the one before it began, so no row separates the two. */
  tight: boolean;
}

/** A col-0 bullet item (not a thematic break such as `- - -`): its marker, else null. */
function bullet(line: string): string | null {
  if (!/^[-*+][ \t]/.test(line) || /^([-*_])(?:[ \t]*\1){2,}[ \t]*$/.test(line)) return null;
  return line[0] as string;
}

/**
 * The source of each chunk, in order. Joined with a blank line they are the document's blocks, none lost. A bullet
 * list with no blank line inside it is also cut between items (and its chunks marked `tight`), so a page that is one
 * enormous list does not become one enormous chunk.
 */
export function splitMarkdown(src: string, opt: ChunkOptions = {}): Chunk[] {
  const maxLines = opt.lines ?? 24;
  const maxChars = opt.chars ?? 3000;
  const lines = src.split("\n");
  const text = (i: number) => (lines[i] as string).replace(/\r$/, "");
  // where a chunk may start (line indexes), and the definitions (label -> line index)
  const safe: boolean[] = new Array(lines.length).fill(false);
  /** lines before which a tight bullet list may be cut: an item of a list that has no other kind of line at column 0 */
  const between: boolean[] = new Array(lines.length).fill(false);
  const defs = new Map<string, { line: number; body: string }>();
  const inside: boolean[] = new Array(lines.length).fill(false);
  let fence: { ch: string; len: number } | null = null;
  let html: RegExp | null = null;
  let blank = true;
  let inDefs = true;
  for (let i = 0; i < lines.length; i++) {
    const line = text(i);
    const isBlank = line.trim() === "";
    if (fence) {
      inside[i] = true;
      const m = FENCE.exec(line);
      if (m && m[1]?.[0] === fence.ch && (m[1]?.length ?? 0) >= fence.len && (m[2] ?? "").trim() === "") fence = null;
      blank = false;
      continue;
    }
    if (html) {
      inside[i] = true;
      if (html.test(line)) html = null;
      blank = false;
      continue;
    }
    if (isBlank) {
      blank = true;
      continue;
    }
    if (blank && opens(line)) safe[i] = true;
    const d: RegExpExecArray | null = DEFINITION.exec(line);
    const isDef: boolean = d !== null && (blank || inDefs || (d[1] ?? "").trim() !== "");
    inDefs = isDef;
    if (d && isDef && !defs.has(label(d[2] as string))) defs.set(label(d[2] as string), { line: i, body: line.slice((d[1] ?? "").length) });
    const f = FENCE.exec(line);
    if (f && !(f[1]?.[0] === "`" && (f[2] ?? "").includes("`"))) fence = { ch: f[1]?.[0] as string, len: f[1]?.length ?? 3 };
    else
      for (const [start, end] of RAW_HTML)
        if (start.test(line)) {
          if (!end.test(line)) html = end;
          break;
        }
    blank = false;
  }
  // a bullet list with no blank line in it can be cut before any of its items
  for (let i = 0; i < lines.length; i++) {
    const mark = inside[i] ? null : bullet(text(i));
    if (mark === null) continue;
    const items: number[] = [];
    let loose = false;
    let j = i + 1;
    for (; j < lines.length; j++) {
      const l = text(j);
      if (l.trim() === "") {
        // a blank line ends the list only if what follows is at column 0 and is not an item
        let k = j;
        while (k < lines.length && text(k).trim() === "") k++;
        const next = k < lines.length ? text(k) : "";
        if (next === "" || !(next[0] === " " || next[0] === "\t" || bullet(next) !== null || /^\d{1,9}[.)](?:[ \t]|$)/.test(next))) break;
        // the list goes on after the blank line: it is loose, and the rest of it is part of it too
        loose = true;
        j = k - 1;
        continue;
      }
      if (l[0] === " " || l[0] === "\t") continue;
      if (bullet(l) !== mark) break;
      items.push(j);
    }
    if (!loose) for (const k of items) between[k] = true;
    i = j - 1;
  }
  // cut: start the first chunk at the first line with text, then cut at a safe line once the chunk is long enough
  const starts: number[] = [];
  let first = 0;
  while (first < lines.length && text(first).trim() === "") first++;
  if (first >= lines.length) return [{ src, tight: false }];
  starts.push(first);
  const tight: boolean[] = [false];
  let chars = 0;
  for (let i = first; i < lines.length; i++) {
    if (i > (starts.at(-1) as number) && (safe[i] || between[i]) && (i - (starts.at(-1) as number) >= maxLines || chars >= maxChars)) {
      starts.push(i);
      tight.push(!safe[i]);
      chars = 0;
    }
    chars += (lines[i] as string).length + 1;
  }
  const chunks = starts.map((s, k) => {
    const end = starts[k + 1] ?? lines.length;
    return lines.slice(s, end).join("\n");
  });
  if (defs.size === 0) return chunks.map((c, k) => ({ src: c, tight: tight[k] as boolean }));
  // a chunk that links through a definition kept elsewhere carries it
  return chunks.map((c, k) => {
    const from = starts[k] as number;
    const to = starts[k + 1] ?? lines.length;
    const extra = new Set<number>();
    for (const m of c.matchAll(LABEL_USE)) {
      const d = defs.get(label(m[2] ? (m[2] as string) : (m[1] as string)));
      if (d !== undefined && (d.line < from || d.line >= to)) extra.add(d.line);
    }
    const src =
      extra.size === 0
        ? c
        : `${c}\n\n${[...extra]
            .sort((a, b) => a - b)
            .map((at) => [...defs.values()].find((d) => d.line === at)?.body ?? "")
            .join("\n")}`;
    return { src, tight: tight[k] as boolean };
  });
}
