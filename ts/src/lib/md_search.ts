// The search match highlight of the markdown viewer, as a pure function over the spans OpenTUI's
// Markdown hands an inline hook. Smart case, like `/`: an all-lower-case query ignores case,
// any capital makes it exact. A match never crosses a span (bold or a link in the middle of a word
// splits it), which is the one place the highlight can miss what `/` found in the source.
import type { MarkdownInlineSpan, RGBA } from "@opentui/core";

/** The smart-case test used by `/` and by the highlight. */
export const smartCase = (q: string): ((s: string) => boolean) =>
  q === q.toLowerCase() ? (s) => s.toLowerCase().includes(q) : (s) => s.includes(q);

/** The [start, end) ranges of `query` in `text`, left to right, not overlapping. */
export function matchRanges(text: string, query: string): [number, number][] {
  if (query === "") return [];
  const hay = query === query.toLowerCase() ? text.toLowerCase() : text;
  const out: [number, number][] = [];
  let at = hay.indexOf(query);
  while (at !== -1) {
    out.push([at, at + query.length]);
    at = hay.indexOf(query, at + query.length);
  }
  return out;
}

/**
 * Split every span around the matches of `query` and give the matched pieces `fg` and the extra
 * `attributes` (bold, underline: a match stays visible in a theme where the colour is close to the text).
 * Spans without a match are returned as they are.
 */
export function highlightSpans(spans: MarkdownInlineSpan[], query: string, fg: RGBA, attributes: number): MarkdownInlineSpan[] {
  if (query === "") return spans;
  const out: MarkdownInlineSpan[] = [];
  for (const span of spans) {
    const ranges = matchRanges(span.text, query);
    if (ranges.length === 0) {
      out.push(span);
      continue;
    }
    let from = 0;
    for (const [a, b] of ranges) {
      if (a > from) out.push({ ...span, text: span.text.slice(from, a) });
      out.push({ ...span, text: span.text.slice(a, b), fg, attributes: (span.attributes ?? 0) | attributes });
      from = b;
    }
    if (from < span.text.length) out.push({ ...span, text: span.text.slice(from) });
  }
  return out;
}
