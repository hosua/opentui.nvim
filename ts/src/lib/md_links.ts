// The links of a markdown document, in reading order, for the viewer's link keys. Pure.
// Fenced and inline code are skipped (a `[x](y)` in a code block is text, not a link).
export interface MdLink {
  /** Position in reading order, from 0. */
  index: number;
  /** The label as written (the URL itself for an autolink). */
  text: string;
  /** The target as written: a URL, a relative path, a `#anchor`. */
  href: string;
  /** The 0-based line of the source the link starts on. */
  line: number;
}

const INLINE = /(?<!!)\[((?:[^\]\\]|\\.)*)\]\(\s*(?:<([^>]+)>|([^)\s<>]+))(?:\s+(?:"[^"]*"|'[^']*'))?\s*\)/g;
const AUTO = /<((?:https?|file|mailto):[^>\s]+)>/g;

/** Blank out inline code spans, keeping the length so offsets still match the source line. */
const maskCode = (line: string): string => line.replace(/(`+)[^`]*?\1/g, (m) => " ".repeat(m.length));

export function extractLinks(content: string): MdLink[] {
  const out: MdLink[] = [];
  let fence: string | null = null;
  content.split("\n").forEach((raw, line) => {
    const open = /^\s{0,3}(`{3,}|~{3,})/.exec(raw);
    if (fence) {
      if (open && (open[1] as string)[0] === fence[0] && (open[1] as string).length >= fence.length) fence = null;
      return;
    }
    if (open) {
      fence = open[1] as string;
      return;
    }
    const text = maskCode(raw);
    const found: { at: number; text: string; href: string }[] = [];
    for (const m of text.matchAll(INLINE)) found.push({ at: m.index, text: m[1] as string, href: (m[2] ?? m[3]) as string });
    for (const m of text.matchAll(AUTO)) found.push({ at: m.index, text: m[1] as string, href: m[1] as string });
    found.sort((a, b) => a.at - b.at);
    for (const f of found) out.push({ index: out.length, text: f.text, href: f.href, line });
  });
  return out;
}

/** The index after moving `dir` steps from `cur` (-1 = none yet), wrapping; -1 when there are no links. */
export function stepLink(count: number, cur: number, dir: 1 | -1): number {
  if (count === 0) return -1;
  if (cur < 0) return dir === 1 ? 0 : count - 1;
  return (cur + dir + count) % count;
}
