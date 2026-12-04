// SectionList as rows: pure, built on rows.ts. This is what frame tests assert on.
// One or two columns (layout.ncols / layout.balance), the cursor as a background band per cell,
// a status line while a search is open or active.
import { score } from "../../fuzzy.ts";
import { balance, GUTTER, MIN_DESC, ncols, type Size, scrollTop } from "../../layout.ts";
import { clip, fit, pad, type Row, rowText, type Seg, width } from "../../rows.ts";
import { contrast, type Theme, tokenColor } from "../../theme.ts";
import { isOpen, type ListState, type RowSpec, rowsOf, type Sect, type Stop, sectionsOf } from "./model.ts";

export interface View {
  /** Exactly `size.h` rows of exactly `size.w` columns. */
  rows: Row[];
  /** Per body row, the stop in the left and right column (for mouse clicks). */
  hits: [Stop | undefined, Stop | undefined][];
  cols: 1 | 2;
  colW: number;
  /** Index into the unscrolled body of the cursor's line. */
  cursorLine: number;
}

interface Line {
  row: Row;
  stop?: Stop;
}

const MEANING = ["danger", "warn", "ok", "info"];
const same = (a: Stop | undefined, b: Stop) => a !== undefined && a.section === b.section && a.row === b.row;
const bgOf = (t: Theme) => (t.transparent ? undefined : t.tokens.bg);

/** Column widths inside one section, so modes, keys and labels line up. */
function columnsOf(rows: RowSpec[]) {
  return {
    mode: Math.max(0, ...rows.map((r) => width(r.mode ?? ""))),
    lhs: Math.max(0, ...rows.map((r) => width(r.lhs ?? ""))),
    label: Math.max(0, ...rows.map((r) => width(r.label))),
    anyHint: rows.some((r) => r.hint),
    keyed: rows.some((r) => r.mode || r.lhs),
  };
}

function rowSegs(r: RowSpec, st: ListState, t: Theme, c: ReturnType<typeof columnsOf>, query: string, avail: number): Seg[] {
  const k = t.tokens;
  const marked = st.marked.includes(r.id);
  const hit = query !== "" && score(query, [r.mode, r.lhs, r.label, r.hint].filter(Boolean).join(" ")) !== null;
  const label = r.disabled ? k.dim : r.hl ? tokenColor(t, r.hl) : hit ? k.match : k.label;
  const segs: Seg[] = [{ t: "  " }];
  if (marked) segs.push({ t: "● ", fg: k.ok, meaning: true });
  else if (!c.keyed && !st.spec.multi) segs.push({ t: "• ", fg: k.bullet });
  else segs.push({ t: "  " });
  if (c.mode > 0) segs.push({ t: `${pad(r.mode ?? "", c.mode)} `, fg: k.mode });
  if (c.lhs > 0) segs.push({ t: `${pad(r.lhs ?? "", c.lhs)}  `, fg: r.disabled ? k.dim : k.key });
  const used = segs.reduce((n, s) => n + width(s.t), 0);
  const labelRoom = Math.max(1, avail - used);
  const lab = clip(r.label, labelRoom);
  segs.push({
    t: c.anyHint && r.hint ? pad(lab, Math.min(c.label, labelRoom)) : lab,
    fg: label,
    underline: hit && !r.hl && !r.disabled,
    meaning: !r.disabled && MEANING.includes(r.hl ?? ""),
  });
  if (r.hint) {
    const room = avail - used - Math.min(c.label, labelRoom) - 2;
    if (room >= 3) segs.push({ t: `  ${clip(r.hint, room)}`, fg: k.desc });
  }
  return segs;
}

function sectionLines(st: ListState, sec: Sect, t: Theme, w: number, query: string): Line[] {
  const k = t.tokens;
  const open = isOpen(st, sec.id);
  const stop: Stop = { section: sec.id };
  const out: Line[] = [];
  const count = sec.intro ? "" : sec.rows === "loading" ? "  (…)" : `  (${rowsOf(sec).length})`;
  out.push({
    row: [
      { t: `${open ? "▾" : "▸"} `, fg: k.section },
      { t: sec.title, fg: k.section, bold: true },
      { t: count, fg: k.desc },
    ],
    stop,
  });
  if (open) {
    if (sec.intro) for (const l of sec.lines) out.push({ row: [{ t: "  " }, { t: l, fg: k.desc }] });
    else if (sec.rows === "loading") out.push({ row: [{ t: "    Loading…", fg: k.desc }] });
    else if (rowsOf(sec).length === 0) out.push({ row: [{ t: "    No items", fg: k.desc }] });
    else {
      const rows = rowsOf(sec);
      const c = columnsOf(rows);
      for (const r of rows) out.push({ row: rowSegs(r, st, t, c, query, w), stop: { section: sec.id, row: r.id } });
    }
  }
  out.push({ row: [] });
  return out;
}

function statusRow(st: ListState, t: Theme, w: number): Row | null {
  const k = t.tokens;
  if (st.nav.searching)
    return fit(
      [
        { t: "/", fg: k.key, bold: true },
        { t: `${st.nav.input}▏`, fg: k.fg },
      ],
      w,
      bgOf(t),
    );
  if (st.nav.query !== "") {
    const note = st.nav.notFound ? "no match" : "n/N next";
    return fit(
      [
        { t: "/", fg: k.key },
        { t: st.nav.query, fg: k.fg },
        { t: `  ${note}`, fg: st.nav.notFound ? k.warn : k.desc },
      ],
      w,
      bgOf(t),
    );
  }
  return null;
}

export function render(st: ListState, size: Size, theme: Theme): View {
  const k = theme.tokens;
  const bg = bgOf(theme);
  const status = statusRow(st, theme, size.w);
  const bodyH = Math.max(1, size.h - (status ? 1 : 0));
  const query = st.nav.query;
  const secs = sectionsOf(st.spec);
  const intro = secs.filter((s) => s.intro);
  const list = secs.filter((s) => !s.intro);

  // One column first, unclipped, to learn how wide the content wants to be.
  const natural = list
    .flatMap((s) => (isOpen(st, s.id) ? rowsOf(s) : []))
    .map((r) => {
      const c = columnsOf([r]);
      return rowSegs(r, st, theme, c, "", 10_000);
    });
  const content = Math.max(20, ...natural.map((s) => s.reduce((n, g) => n + width(g.t), 0)));
  const minCol = Math.max(
    20,
    ...list
      .flatMap((s) => (isOpen(st, s.id) ? rowsOf(s) : []))
      .map((r) => {
        const fixed = rowSegs({ ...r, hint: undefined }, st, theme, columnsOf([r]), "", 10_000).reduce((n, g) => n + width(g.t), 0);
        return fixed + (r.hint ? Math.min(MIN_DESC, width(r.hint) + 2) : 0);
      }),
  );
  const cols = ncols(st.spec.columns ?? "auto", { avail: size.w, content, nblocks: list.length, minCol });
  const colW = cols === 2 ? Math.floor((size.w - GUTTER) / 2) : size.w;

  const introLines = intro.flatMap((s) => sectionLines(st, s, theme, size.w, query));
  const blocks = list.map((s) => sectionLines(st, s, theme, colW, query));
  const split = cols === 2 ? balance(blocks.map((b) => ({ h: b.length }))) : blocks.length;
  const left = blocks.slice(0, split).flat();
  const right = blocks.slice(split).flat();

  const lines: { l: Line; r?: Line; full: boolean }[] = introLines.map((l) => ({ l, full: true }));
  const n = cols === 2 ? Math.max(left.length, right.length) : left.length;
  for (let i = 0; i < n; i++) {
    const l = left[i] ?? { row: [] };
    const r = cols === 2 ? (right[i] ?? { row: [] }) : undefined;
    lines.push({ l, r, full: false });
  }
  while (
    lines.length > 0 &&
    (lines[lines.length - 1] as { l: Line }).l.row.length === 0 &&
    !(lines[lines.length - 1] as { r?: Line }).r?.row.length
  )
    lines.pop();

  const band = (line: Line, w: number): Row => {
    const selected = same(st.cursor, line.stop ?? { section: "\u0000" }) && line.stop !== undefined;
    if (!selected)
      return fit(
        line.row.map(({ meaning: _m, ...s }) => ({ ...s, fg: s.fg ?? k.fg })),
        w,
        bg,
      );
    // Everything on the band is select_fg on select_bg; only a meaning colour that still
    // reads on the band keeps its hue.
    return fit(
      line.row.map(({ meaning, ...s }) => ({
        ...s,
        fg: meaning && s.fg !== undefined && contrast(s.fg, k.select_bg) >= theme.minContrast ? s.fg : k.select_fg,
      })),
      w,
      k.select_bg,
    ).map((s) => ({ ...s, fg: s.fg ?? k.select_fg, bg: k.select_bg }));
  };

  const rightW = size.w - colW - GUTTER;
  const all: Row[] = [];
  const hits: [Stop | undefined, Stop | undefined][] = [];
  let cursorLine = 0;
  lines.forEach((ln, i) => {
    if (ln.full || ln.r === undefined) {
      all.push(band(ln.l, size.w));
      hits.push([ln.l.stop, undefined]);
    } else {
      all.push([...band(ln.l, colW), { t: " ".repeat(GUTTER), bg }, ...band(ln.r, rightW)]);
      hits.push([ln.l.stop, ln.r.stop]);
    }
    if (same(ln.l.stop, st.cursor) || same(ln.r?.stop, st.cursor)) cursorLine = i;
  });
  const top = scrollTop(cursorLine, all.length, bodyH);
  const shown = all.slice(top, top + bodyH);
  const shownHits = hits.slice(top, top + bodyH);
  while (shown.length < bodyH) {
    shown.push(fit([], size.w, bg));
    shownHits.push([undefined, undefined]);
  }
  const rows = shown.map((r) => fit(r, size.w, bg));
  if (status) rows.push(status);
  return { rows, hits: shownHits, cols, colW, cursorLine: cursorLine - top };
}

export const rows = (st: ListState, size: Size, theme: Theme): Row[] => render(st, size, theme).rows;
export const frameText = (st: ListState, size: Size, theme: Theme): string => rows(st, size, theme).map(rowText).join("\n");
