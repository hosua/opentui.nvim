// SectionList as rows: pure, built on rows.ts. This is what frame tests assert on.
// One or two columns (layout.ncols / layout.balance), the cursor as a background band per cell,
// a status line while a search is open or active.
import { score } from "../../fuzzy.ts";
import { balance, GUTTER, MIN_DESC, ncols, type Size, scrollTop } from "../../layout.ts";
import { clip, fit, pad, type Row, rowText, type Seg, width } from "../../rows.ts";
import { contrast, DEFAULT_THEME, matchColor, mix, type Theme, tokenColor } from "../../theme.ts";
import { bandRow } from "../common.ts";
import { wrapIntro } from "./intro.ts";
import {
  filterCounts,
  filterText,
  type Grp,
  type IntroSeg,
  isFilter,
  isOpen,
  type ListState,
  type RowSpec,
  rangeRows,
  rowsOf,
  type Sect,
  type Stop,
  sectionsOf,
  shown as shownState,
} from "./model.ts";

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
  /** The section this line belongs to, and its group: what a selected header lights up. */
  sec?: string;
  grp?: string;
}

/** A run of lines that moves between the two columns as one. */
interface Block {
  lines: Line[];
  /** Starts with a blank line that is dropped at the top of a column. */
  leadBlank: boolean;
}

const MEANING = ["danger", "warn", "ok", "info"];

/**
 * The quiet band behind a selected section or group: the page moved toward the selection colour as
 * far as every text colour still reads on it (the guard's ratio). A theme where no step is quiet
 * enough gets no scope band, and the cursor row alone.
 */
export function scopeBg(t: Theme): string | undefined {
  const k = t.tokens;
  const texts = [k.label, k.desc, k.key, k.mode, k.section];
  for (const step of [0.5, 0.4, 0.3, 0.2, 0.12]) {
    const bg = mix(k.bg, k.select_bg, step);
    if (texts.every((c) => contrast(c, bg) >= t.minContrast)) return bg;
  }
  return undefined;
}
const same = (a: Stop | undefined, b: Stop) => a !== undefined && a.section === b.section && a.row === b.row && a.group === b.group;
const bgOf = (t: Theme) => (t.transparent ? undefined : t.tokens.bg);

interface Cols {
  mode: number;
  lhs: number;
  label: number;
  anyHint: boolean;
  keyed: boolean;
  /** Cells between the key and the label. */
  gap: number;
}

/** Column widths inside one section, so modes, keys and labels line up. */
function columnsOf(rows: RowSpec[]): Cols {
  return {
    mode: Math.max(0, ...rows.map((r) => width(r.mode ?? ""))),
    lhs: Math.max(0, ...rows.map((r) => width(r.lhs ?? ""))),
    label: Math.max(0, ...rows.map((r) => width(r.label))),
    anyHint: rows.some((r) => r.hint),
    keyed: rows.some((r) => r.mode || r.lhs),
    gap: 2,
  };
}

/**
 * `row_columns`: one set of columns for every open section. The mode letters take a fixed width and
 * the key column is as wide as the longest key on screen, capped at `lhs_max` (longer keys end in …).
 */
function sharedColumns(st: ListState): Cols | undefined {
  const rc = st.spec.row_columns;
  if (!rc) return undefined;
  let lhs = 3;
  const rows: RowSpec[] = [];
  for (const s of sectionsOf(st.spec)) {
    if (s.intro || !isOpen(st, s.id)) continue;
    for (const r of rowsOf(s)) {
      rows.push(r);
      lhs = Math.max(lhs, width(r.lhs ?? ""));
    }
  }
  return {
    mode: rc.mode ?? 5,
    lhs: Math.min(lhs, rc.lhs_max ?? 22),
    label: Math.max(0, ...rows.map((r) => width(r.label))),
    anyHint: rows.some((r) => r.hint),
    keyed: true,
    gap: 1,
  };
}

function rowSegs(r: RowSpec, st: ListState, t: Theme, c: Cols, query: string, avail: number): Seg[] {
  const k = t.tokens;
  const marked = st.marked.includes(r.id);
  const hit = query !== "" && score(query, [r.mode, r.lhs, r.label, r.hint].filter(Boolean).join(" ")) !== null;
  const label = r.disabled ? k.dim : r.hl ? tokenColor(t, r.hl) : hit ? matchColor(t) : k.label;
  const segs: Seg[] = [{ t: "  " }];
  if (marked) segs.push({ t: "● ", fg: k.ok, meaning: true });
  else if (st.spec.multi && st.range !== undefined && rangeRows(st).includes(r.id)) segs.push({ t: "○ ", fg: k.key, bold: true });
  else if (!c.keyed && !st.spec.multi) segs.push({ t: "• ", fg: k.bullet });
  else segs.push({ t: "  " });
  if (c.mode > 0) segs.push({ t: `${pad(r.mode ?? "", c.mode)} `, fg: k.mode });
  if (c.lhs > 0) segs.push({ t: `${pad(clip(r.lhs ?? "", c.lhs), c.lhs)}${" ".repeat(c.gap)}`, fg: r.disabled ? k.dim : k.key });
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

const blankLine = (sec?: string, grp?: string): Line => ({ row: [], sec, grp });

/** The count of a section's header: rows only, a group title is not a row. */
const countOf = (sec: Sect): string => (sec.rows === "loading" ? "…" : String(rowsOf(sec).length));

function headerLine(st: ListState, sec: Sect, t: Theme, inline: boolean): Line {
  const k = t.tokens;
  const open = isOpen(st, sec.id);
  const chev = { t: `${open ? "▾" : "▸"} `, fg: k.section };
  const title = { t: sec.title, fg: k.section, bold: true };
  const stop: Stop = { section: sec.id };
  const sub = sec.subtitle ? [{ t: `  ·  ${sec.subtitle}`, fg: k.desc }] : [];
  if (inline) {
    const count = sec.intro || sec.hideCount ? [] : [{ t: ` (${countOf(sec)})`, fg: k.desc }];
    return { row: [{ t: "  " }, chev, title, ...count, ...sub], stop, sec: sec.id };
  }
  const count = sec.intro || sec.hideCount ? "" : sec.rows === "loading" ? "  (…)" : `  (${rowsOf(sec).length})`;
  return { row: [chev, title, { t: count, fg: k.desc }, ...sub], stop, sec: sec.id };
}

function groupLine(sec: Sect, g: Grp, t: Theme): Line {
  return { row: [{ t: `  ${g.title}`, fg: t.tokens.label, bold: true }], stop: { section: sec.id, group: g.id }, sec: sec.id, grp: g.id };
}

function introLines(st: ListState, sec: Sect, t: Theme, w: number, inline: boolean): Line[] {
  const k = t.tokens;
  const out: Line[] = [headerLine(st, sec, t, inline)];
  if (isOpen(st, sec.id)) {
    const indent = inline ? 4 : 2;
    // plain text keeps its colour; styled segments name a token
    const plain = sec.lines.every((l) => typeof l === "string");
    const lines = plain ? sec.lines.map((l): IntroSeg[] => [{ t: l as string }]) : wrapIntro(sec.lines, w, indent);
    for (const segs of lines)
      out.push({
        row: [{ t: " ".repeat(indent) }, ...segs.map((x) => ({ t: x.t, fg: x.hl ? tokenColor(t, x.hl, "desc") : k.desc }))],
        sec: sec.id,
      });
  }
  out.push(blankLine());
  return out;
}

/**
 * One section as blocks. A block moves between the two columns whole. In the default style that is
 * the section (header, rows, a blank line after). `inline` follows keymap-helper: the header reads
 * `▾ Title (N)  ·  subtitle`, a blank line leads each block, and each group after the first is a block.
 */
function sectionBlocks(st: ListState, sec: Sect, t: Theme, w: number, query: string, shared: Cols | undefined, first: boolean): Block[] {
  const k = t.tokens;
  const inline = st.spec.section_style === "inline";
  const open = isOpen(st, sec.id);
  const head = headerLine(st, sec, t, inline);
  const rowLine = (r: RowSpec, c: Cols, grp?: string): Line => ({
    row: rowSegs(r, st, t, c, query, w),
    stop: { section: sec.id, row: r.id },
    sec: sec.id,
    grp,
  });
  const note = (text: string): Line => ({ row: [{ t: `    ${text}`, fg: k.desc }], sec: sec.id });

  let block: Block = { lines: inline && !first ? [blankLine()] : [], leadBlank: inline && !first };
  const blocks: Block[] = [block];
  block.lines.push(head);
  if (open) {
    if (sec.rows === "loading") block.lines.push(note("Loading…"));
    else if (rowsOf(sec).length === 0) block.lines.push(note("No items"));
    else {
      const c = shared ?? columnsOf(rowsOf(sec));
      const groups: Grp[] = sec.groups ?? [{ id: "", rows: rowsOf(sec) }];
      groups.forEach((g, gi) => {
        if (g.title !== undefined) {
          if (inline && gi > 0) {
            block = { lines: [], leadBlank: true };
            blocks.push(block);
          }
          block.lines.push(blankLine(sec.id, g.id), groupLine(sec, g, t));
        }
        for (const r of g.rows) block.lines.push(rowLine(r, c, g.id));
      });
    }
  }
  if (!inline) block.lines.push(blankLine());
  return blocks;
}

/** The query line of a filter list: `/query` and how many rows are left of how many there are. */
function filterRow(st: ListState, t: Theme, w: number): Row | null {
  const k = t.tokens;
  const q = filterText(st);
  if (!st.nav.searching && q === "") return null;
  const { shown, total } = filterCounts(st);
  const count = shown === 0 ? "no match" : `${shown} of ${total}`;
  const left: Row = st.nav.searching
    ? [
        { t: "/", fg: k.key, bold: true },
        { t: `${st.nav.input}▏`, fg: k.fg },
      ]
    : [
        { t: "/", fg: k.key },
        { t: q, fg: k.fg },
      ];
  const right = `${count} `;
  const used = left.reduce((n, g) => n + width(g.t), 0);
  const gap = Math.max(2, w - used - width(right));
  return fit([...left, { t: " ".repeat(gap) }, { t: right, fg: shown === 0 ? k.warn : k.desc }], w, bgOf(t));
}

function statusRow(st: ListState, t: Theme, w: number): Row | null {
  const k = t.tokens;
  if (isFilter(st.spec)) return filterRow(st, t, w);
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

/** The width the open rows want in one column, unclipped (a preview pane leaves the list this much). */
export function naturalWidth(full: ListState): number {
  const st = shownState(full);
  let w = 20;
  for (const s of sectionsOf(st.spec)) {
    if (!isOpen(st, s.id)) continue;
    for (const r of rowsOf(s))
      w = Math.max(
        w,
        rowSegs(r, st, DEFAULT_THEME, columnsOf([r]), "", 10_000).reduce((n, g) => n + width(g.t), 0),
      );
  }
  return w;
}

/** Width of a line's text, for sizing. */
const lineWidth = (l: Line): number => l.row.reduce((n, g) => n + width(g.t), 0);

export function render(full: ListState, size: Size, theme: Theme): View {
  const bg = bgOf(theme);
  const status = statusRow(full, theme, size.w);
  const bodyH = Math.max(1, size.h - (status ? 1 : 0));
  // under a filter the rows drawn are the ones that match, and the matched letters are the filter's
  const st = shownState(full);
  const query = isFilter(full.spec) ? filterText(full) : st.nav.query;
  const secs = sectionsOf(st.spec);
  const intro = secs.filter((s) => s.intro);
  const list = secs.filter((s) => !s.intro);
  const inline = st.spec.section_style === "inline";
  const shared = sharedColumns(st);
  const labelMin = st.spec.label_min;
  // inline cells keep one cell clear of their right edge, so a line never touches the border
  const edge = inline ? 1 : 0;
  const openRows = list.flatMap((s) => (isOpen(st, s.id) ? rowsOf(s) : []));

  // One column first, unclipped, to learn how wide the content wants to be.
  let content: number;
  if (inline) {
    const wide = list.flatMap((s, i) => sectionBlocks(st, s, theme, 10_000, "", shared, i === 0));
    content = Math.max(20, ...wide.flatMap((b) => b.lines.map((l) => lineWidth(l) + edge)));
  } else {
    const natural = openRows.map((r) => rowSegs(r, st, theme, columnsOf([r]), "", 10_000));
    content = Math.max(20, ...natural.map((s) => s.reduce((n, g) => n + width(g.t), 0)));
  }
  const textWidth = (segs: Seg[]) => segs.reduce((n, g) => n + width(g.t), 0);
  let minCol: number;
  if (shared && labelMin !== undefined) {
    // the narrowest useful column: indent, marker slot, modes, keys, then `label_min` cells of label
    minCol = 4 + shared.mode + 1 + shared.lhs + shared.gap + labelMin + edge;
  } else if (labelMin !== undefined) {
    minCol = Math.max(
      20,
      ...openRows.map((r) => {
        const head = textWidth(rowSegs({ ...r, label: "", hint: undefined }, st, theme, shared ?? columnsOf([r]), "", 10_000));
        return head + Math.min(labelMin, width(r.label)) + (r.hint ? Math.min(MIN_DESC, width(r.hint) + 2) : 0) + edge;
      }),
    );
  } else {
    minCol = Math.max(
      20,
      ...openRows.map((r) => {
        const fixed = textWidth(rowSegs({ ...r, hint: undefined }, st, theme, shared ?? columnsOf([r]), "", 10_000));
        return fixed + (r.hint ? Math.min(MIN_DESC, width(r.hint) + 2) : 0);
      }),
    );
  }
  const measured = list.flatMap((s, i) => sectionBlocks(st, s, theme, 10_000, "", shared, i === 0));
  const cols = ncols(st.spec.columns ?? "auto", {
    avail: size.w,
    content: st.spec.max_width === undefined ? content : Math.min(content, st.spec.max_width),
    nblocks: measured.length,
    minCol,
  });
  const colW = cols === 2 ? Math.floor((size.w - GUTTER) / 2) : size.w;

  const introOut = intro.flatMap((s) => introLines(st, s, theme, size.w, inline));
  const blocks = list.flatMap((s, i) => sectionBlocks(st, s, theme, (cols === 2 ? colW : size.w) - edge, query, shared, i === 0));
  const split = cols === 2 ? balance(blocks.map((b) => ({ h: b.lines.length, leadBlank: b.leadBlank }))) : blocks.length;
  const fill = (into: Line[], bs: Block[]) => {
    for (const b of bs)
      b.lines.forEach((l, j) => {
        // a blank that leads a block is dropped at the top of a column
        if (!(j === 0 && b.leadBlank && into.length === 0)) into.push(l);
      });
  };
  const left: Line[] = [];
  const right: Line[] = [];
  fill(left, blocks.slice(0, split));
  fill(right, blocks.slice(split));

  const lines: { l: Line; r?: Line; full: boolean }[] = introOut.map((l) => ({ l, full: true }));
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

  // a filter that leaves nothing says so in the body, not only in the status line
  if (isFilter(full.spec) && filterText(full) !== "" && filterCounts(full).shown === 0)
    lines.splice(0, lines.length, { l: { row: [{ t: "  No matches", fg: theme.tokens.desc }] }, full: true });

  // A selected header lights its whole section (or group) in a quiet band.
  const cur = st.cursor;
  // (only in the inline style and in sections that have groups: a plain list keeps one band)
  const grouped = secs.some((x) => x.id === cur.section && x.groups !== undefined);
  const scopeBgColor = cur.row === undefined && (inline || grouped) ? scopeBg(theme) : undefined;
  const scoped = (line: Line): boolean =>
    scopeBgColor !== undefined && line.sec === cur.section && (cur.group === undefined || (line.grp === cur.group && line.row.length > 0));
  const band = (line: Line, w: number): Row => {
    const selected = same(cur, line.stop ?? { section: "\u0000" }) && line.stop !== undefined;
    const row = inline ? fit(line.row, w - edge) : line.row;
    const out = bandRow(row, selected, w, theme);
    return !selected && scoped(line) ? out.map((x) => ({ ...x, bg: scopeBgColor })) : out;
  };

  const rightW = inline ? colW : size.w - colW - GUTTER;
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
