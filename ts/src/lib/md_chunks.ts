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
/** A link reference definition on one line: `[label]: target`. */
const DEFINITION = /^ {0,3}\[((?:[^\][\\]|\\.)+)\]:[ \t]*\S/;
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

/** The source of each chunk, in order. Joined with a blank line they are the document's blocks, none lost. */
export function splitMarkdown(src: string, opt: ChunkOptions = {}): string[] {
  const maxLines = opt.lines ?? 40;
  const maxChars = opt.chars ?? 6000;
  const lines = src.split("\n");
  const text = (i: number) => (lines[i] as string).replace(/\r$/, "");
  // where a chunk may start (line indexes), and the definitions (label -> line index)
  const safe: boolean[] = new Array(lines.length).fill(false);
  const defs = new Map<string, number>();
  let fence: { ch: string; len: number } | null = null;
  let html: RegExp | null = null;
  let blank = true;
  let inDefs = true;
  for (let i = 0; i < lines.length; i++) {
    const line = text(i);
    const isBlank = line.trim() === "";
    if (fence) {
      const m = FENCE.exec(line);
      if (m && m[1]?.[0] === fence.ch && (m[1]?.length ?? 0) >= fence.len && (m[2] ?? "").trim() === "") fence = null;
      blank = false;
      continue;
    }
    if (html) {
      if (html.test(line)) html = null;
      blank = false;
      continue;
    }
    if (isBlank) {
      blank = true;
      continue;
    }
    if (blank && opens(line)) safe[i] = true;
    const d: RegExpExecArray | null = blank || inDefs ? DEFINITION.exec(line) : null;
    inDefs = d !== null;
    if (d && !defs.has(label(d[1] as string))) defs.set(label(d[1] as string), i);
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
  // cut: start the first chunk at the first line with text, then cut at a safe line once the chunk is long enough
  const starts: number[] = [];
  let first = 0;
  while (first < lines.length && text(first).trim() === "") first++;
  if (first >= lines.length) return [src];
  starts.push(first);
  let chars = 0;
  for (let i = first; i < lines.length; i++) {
    if (i > (starts.at(-1) as number) && safe[i] && (i - (starts.at(-1) as number) >= maxLines || chars >= maxChars)) {
      starts.push(i);
      chars = 0;
    }
    chars += (lines[i] as string).length + 1;
  }
  const chunks = starts.map((s, k) => {
    const end = starts[k + 1] ?? lines.length;
    return lines.slice(s, end).join("\n");
  });
  if (defs.size === 0) return chunks;
  // a chunk that links through a definition kept elsewhere carries it
  return chunks.map((c, k) => {
    const from = starts[k] as number;
    const to = starts[k + 1] ?? lines.length;
    const extra = new Set<number>();
    for (const m of c.matchAll(LABEL_USE)) {
      const at = defs.get(label(m[2] ? (m[2] as string) : (m[1] as string)));
      if (at !== undefined && (at < from || at >= to)) extra.add(at);
    }
    return extra.size === 0
      ? c
      : `${c}\n\n${[...extra]
          .sort((a, b) => a - b)
          .map(text)
          .join("\n")}`;
  });
}
