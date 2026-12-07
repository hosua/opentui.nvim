// Drawing helpers table and tree share: the search status row, a body of rows scrolled around the
// cursor, and the empty and loading lines. Pure.
import { scrollTop } from "../layout.ts";
import type { Nav } from "../nav.ts";
import { fit, type Row, width } from "../rows.ts";
import type { Theme } from "../theme.ts";
import { bgOf } from "./common.ts";

/** The row under the body while the `/` prompt is open or a search is active; null otherwise. */
export function searchStatus(nav: Nav, t: Theme, w: number): Row | null {
  const k = t.tokens;
  if (nav.searching)
    return fit(
      [
        { t: "/", fg: k.key, bold: true },
        { t: `${nav.input}▏`, fg: k.fg },
      ],
      w,
      bgOf(t),
    );
  if (nav.query !== "")
    return fit(
      [
        { t: "/", fg: k.key },
        { t: nav.query, fg: k.fg },
        { t: `  ${nav.notFound ? "no match" : "n/N next"}`, fg: nav.notFound ? k.warn : k.desc },
      ],
      w,
      bgOf(t),
    );
  return null;
}

/** The query line of a filtered table: `/query` and how many rows are left of how many there are. Null when no filter is open or kept. */
export function filterStatus(nav: Nav, shown: number, total: number, t: Theme, w: number): Row | null {
  const k = t.tokens;
  const q = nav.searching ? nav.input : nav.query;
  if (!nav.searching && q === "") return null;
  const left: Row = nav.searching
    ? [
        { t: "/", fg: k.key, bold: true },
        { t: `${nav.input}▏`, fg: k.fg },
      ]
    : [
        { t: "/", fg: k.key },
        { t: q, fg: k.fg },
      ];
  const right = `${shown === 0 ? "no match" : `${shown} of ${total}`} `;
  const used = left.reduce((n, g) => n + width(g.t), 0);
  return fit(
    [...left, { t: " ".repeat(Math.max(2, w - used - width(right))) }, { t: right, fg: shown === 0 ? k.warn : k.desc }],
    w,
    bgOf(t),
  );
}

/** `lines` scrolled so `cursor` is on screen, padded to `h` rows of `w`. Returns the rows and the first line shown. */
export function scrolled(lines: Row[], cursor: number, h: number, w: number, t: Theme): { rows: Row[]; top: number } {
  const top = scrollTop(cursor, lines.length, h);
  const rows = lines.slice(top, top + h).map((r) => fit(r, w, bgOf(t)));
  while (rows.length < h) rows.push(fit([], w, bgOf(t)));
  return { rows, top };
}

/** A dim one-line note (empty and loading states), indented like a row. */
export const noteRow = (text: string, t: Theme): Row => [{ t: `  ${text}`, fg: t.tokens.desc }];
