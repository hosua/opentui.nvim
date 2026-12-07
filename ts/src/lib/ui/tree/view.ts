// Tree as rows: indent, chevron, label and hint, the cursor as a band, a note line under a node
// whose children are loading, failed or absent. Pure; frame tests assert on it.
import type { Size } from "../../layout.ts";
import { clip, fit, pad, type Row, type Seg, width } from "../../rows.ts";
import { type Theme, tokenColor } from "../../theme.ts";
import { bandRow } from "../common.ts";
import { rangeBetween } from "../flat.ts";
import { noteRow, scrolled, searchStatus } from "../flat_view.ts";
import { lines, type Note, type TreeState, type Vis } from "./model.ts";

const MEANING = ["danger", "warn", "ok", "info"];

export interface TreeView {
  rows: Row[];
  /** Per screen line, the node id on it (undefined on notes, the status and blanks). */
  ids: (string | undefined)[];
}

function nodeRow(v: Vis, st: TreeState, t: Theme, labelW: number, w: number, ranged = false): Row {
  const k = t.tokens;
  const n = v.node;
  const hl = n.disabled ? k.dim : n.hl ? tokenColor(t, n.hl) : k.label;
  const meaning = !n.disabled && MEANING.includes(n.hl ?? "");
  const segs: Seg[] = [{ t: "  " }];
  if (st.spec.multi)
    segs.push(st.marked.includes(n.id) ? { t: "● ", fg: k.ok, meaning: true } : ranged ? { t: "○ ", fg: k.key, bold: true } : { t: "  " });
  segs.push({ t: "  ".repeat(v.depth) });
  segs.push({ t: v.expandable ? `${v.open ? "▾" : "▸"} ` : "  ", fg: k.section });
  const used = segs.reduce((a, s) => a + width(s.t), 0);
  const room = Math.max(1, w - used);
  const label = clip(n.label, room);
  // labelW is indent + chevron + label of the widest node, so the hints of every depth line up.
  const cell = Math.min(Math.max(0, labelW - 2 * v.depth - 2), room);
  segs.push({ t: n.hint ? pad(label, cell) : label, fg: hl, meaning });
  if (n.hint) {
    const left = w - used - cell - 2;
    if (left >= 3) segs.push({ t: `  ${clip(n.hint, left)}`, fg: k.desc });
  }
  return segs;
}

function noteLine(n: Note, st: TreeState, t: Theme): Row {
  const k = t.tokens;
  const indent = 2 + (st.spec.multi ? 2 : 0) + 2 * n.depth + 2;
  const fg = n.note === "error" ? k.warn : k.desc;
  return [{ t: " ".repeat(indent) }, { t: n.note === "error" ? `✗ ${n.text}` : n.text, fg }];
}

export function render(st: TreeState, size: Size, theme: Theme): TreeView {
  const status = searchStatus(st.nav, theme, size.w);
  const bodyH = Math.max(1, size.h - (status ? 1 : 0));
  let out: Row[] = [];
  let ids: (string | undefined)[] = [];
  let cursorLine = 0;
  if (st.spec.rows === "loading") {
    out = [noteRow("Loading…", theme)];
    ids = [undefined];
  } else {
    const all = lines(st);
    const nodes = all.filter((l): l is Vis => "node" in l);
    if (nodes.length === 0) {
      out = [noteRow(st.spec.empty ?? "Nothing here", theme)];
      ids = [undefined];
    }
    // Hints line up across the visible nodes, within half the window.
    const labelW = Math.min(Math.floor(size.w / 2), Math.max(0, ...nodes.map((v) => 2 * v.depth + 2 + width(v.node.label))));
    const ranged = new Set(
      rangeBetween(
        nodes.map((v) => v.node.id),
        st.range,
        st.cursor,
      ),
    );
    all.forEach((l) => {
      if ("node" in l) {
        const sel = l.node.id === st.cursor;
        if (sel) cursorLine = out.length;
        out.push(bandRow(nodeRow(l, st, theme, labelW, size.w, ranged.has(l.node.id)), sel, size.w, theme));
        ids.push(l.node.id);
      } else {
        out.push(noteLine(l, st, theme));
        ids.push(undefined);
      }
    });
  }
  const { rows: body, top } = scrolled(out, cursorLine, bodyH, size.w, theme);
  const rows = body;
  const screenIds: (string | undefined)[] = Array.from({ length: bodyH }, (_, i) => ids[top + i]);
  if (status) {
    rows.push(fit(status, size.w));
    screenIds.push(undefined);
  }
  return { rows, ids: screenIds };
}

export const frameText = (st: TreeState, size: Size, theme: Theme): string =>
  render(st, size, theme)
    .rows.map((r) => r.map((s) => s.t).join(""))
    .join("\n");
