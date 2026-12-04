// The intro of a list as lines: plain text as written, styled segments wrapped to the window.
// A styled line is a list of segments; the ones marked `sep` are the places it may break. Text
// between two separators is never split. A wrapped line drops the separator it broke at, and the
// next line hangs under the label (`hang` cells). Pure: widths in, segments out.
import { width } from "../../rows.ts";
import type { IntroLine, IntroSeg } from "./model.ts";

/** One drawn line of the intro, after the indent: styled pieces. */
export type IntroOut = IntroSeg[];

const widthOf = (segs: readonly IntroSeg[]) => segs.reduce((n, s) => n + width(s.t), 0);

/**
 * The intro's lines for a window `w` cells wide (`indent` cells of margin on the left; the text
 * keeps one cell clear of the right edge, so a line never touches the border).
 */
export function wrapIntro(lines: readonly IntroLine[], w: number, indent: number): IntroOut[] {
  const out: IntroOut[] = [];
  const room = w - 1;
  for (const line of lines) {
    if (typeof line === "string") {
      out.push(line === "" ? [] : [{ t: line }]);
      continue;
    }
    // split the segments into items at the separators
    const items: IntroSeg[][] = [[]];
    const seps: IntroSeg[] = [];
    for (const seg of line.segs) {
      if (seg.sep) {
        seps.push(seg);
        items.push([]);
      } else (items[items.length - 1] as IntroSeg[]).push(seg);
    }
    const hang = line.hang ?? 0;
    let cur: IntroSeg[] = [];
    let curW = 0;
    items.forEach((item, i) => {
      const iw = widthOf(item);
      const sep = seps[i - 1];
      if (i > 0 && cur.length > 0 && sep && indent + curW + width(sep.t) + iw > room) {
        // break here: the separator is dropped and the next line hangs under the label
        out.push(cur);
        cur = hang > 0 ? [{ t: " ".repeat(hang) }] : [];
        curW = hang;
      } else if (i > 0 && sep) {
        cur.push(sep);
        curW += width(sep.t);
      }
      cur.push(...item);
      curW += iw;
    });
    out.push(cur);
  }
  return out;
}
