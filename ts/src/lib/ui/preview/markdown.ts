// Markdown in a preview pane as styled rows: headings, bold, italic, `code`, links, lists, quotes and
// fenced code. A line scanner with one bit of state (inside a fence), not a parser: a preview is a
// glance, and the pane is one line per source line (long lines are clipped like any other). Colours are
// theme tokens, so a theme change needs nothing here. Pure.
import type { Row, Seg } from "../../rows.ts";
import { readable, type Tokens } from "../../theme.ts";
import { highlight } from "./highlight.ts";

const INLINE = /(\*\*[^*\n]+\*\*|__[^_\n]+__|`[^`\n]+`|\[[^\]\n]+\]\([^)\n]*\)|\*[^*\s][^*\n]*\*|_[^_\s][^_\n]*_)/g;

/** Inline markup of one line as segments. `base` is the colour of plain text. */
export function inline(text: string, k: Tokens, base: string = k.fg, bold = false): Seg[] {
  const out: Seg[] = [];
  let at = 0;
  for (const m of text.matchAll(INLINE)) {
    if (m.index > at) out.push({ t: text.slice(at, m.index), fg: base, bold: bold || undefined });
    const s = m[0];
    if (s.startsWith("**") || s.startsWith("__")) out.push({ t: s.slice(2, -2), fg: base, bold: true });
    else if (s.startsWith("`")) out.push({ t: s.slice(1, -1), fg: readable(k.match, k.bg, k) });
    else if (s.startsWith("[")) {
      const close = s.indexOf("](");
      out.push({ t: s.slice(1, close), fg: k.info, underline: true });
    } else out.push({ t: s.slice(1, -1), fg: base, italic: true, bold: bold || undefined });
    at = m.index + s.length;
  }
  if (at < text.length) out.push({ t: text.slice(at), fg: base, bold: bold || undefined });
  return out.length > 0 ? out : [{ t: "", fg: base }];
}

/** The rows of a whole markdown text, one per source line (a fence marker line keeps its row). */
export function markdownRows(lines: readonly string[], k: Tokens): Row[] {
  const out: Row[] = [];
  let fence: { mark: string; lang?: string; from: number } | undefined;
  const code: string[] = [];
  const flush = () => {
    const f = fence;
    if (!f) return;
    const coloured = f.lang ? highlight(code, f.lang, k) : null;
    code.forEach((l, i) => {
      out[f.from + 1 + i] = coloured?.[i] ?? [{ t: l, fg: k.desc }];
    });
  };
  for (const raw of lines) {
    const fm = /^\s{0,3}(`{3,}|~{3,})\s*([\w+-]*)/.exec(raw);
    if (fence) {
      if (fm && (fm[1] as string).startsWith(fence.mark[0] as string) && (fm[1] as string).length >= fence.mark.length && !fm[2]) {
        flush();
        out.push([{ t: raw, fg: k.dim }]);
        fence = undefined;
        code.length = 0;
      } else {
        out.push([{ t: raw, fg: k.desc }]);
        code.push(raw);
      }
      continue;
    }
    if (fm) {
      fence = { mark: fm[1] as string, lang: fm[2] || undefined, from: out.length };
      out.push([{ t: raw, fg: k.dim }]);
      continue;
    }
    const h = /^(#{1,6})\s+(.*)$/.exec(raw);
    if (h) {
      out.push([{ t: `${h[1]} `, fg: k.dim }, ...inline(h[2] as string, k, k.section, true)]);
      continue;
    }
    if (/^\s*([-*_])(\s*\1){2,}\s*$/.test(raw)) {
      out.push([{ t: raw, fg: k.border }]);
      continue;
    }
    const q = /^(\s*>+\s?)(.*)$/.exec(raw);
    if (q) {
      out.push([{ t: q[1] as string, fg: k.border }, ...inline(q[2] as string, k, k.desc)]);
      continue;
    }
    const li = /^(\s*)([-*+]|\d+[.)])(\s+)(\[[ xX]\]\s+)?(.*)$/.exec(raw);
    if (li) {
      const task = li[4] ? [{ t: li[4], fg: /x/i.test(li[4]) ? k.ok : k.desc }] : [];
      out.push([
        { t: li[1] as string },
        { t: li[2] as string, fg: k.bullet },
        { t: li[3] as string },
        ...task,
        ...inline(li[5] as string, k),
      ]);
      continue;
    }
    out.push(inline(raw, k));
  }
  // an unclosed fence still colours what it has
  flush();
  return out;
}
