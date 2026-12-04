// Tabs as rows: the strip (`1 Sessions  2 Processes`), a rule, then the active tab's body. The
// strip is the style of the session-mgr mockup: the number in the key colour, the active title
// bold and underlined in the section colour, the others dim. Pure.
import type { Size } from "../../layout.ts";
import { fit, type Row, type Seg, width } from "../../rows.ts";
import type { Theme } from "../../theme.ts";
import { bgOf } from "../common.ts";
import type { Action, KindView } from "../kind.ts";
import { bodySize, kindOfTab, type TabsState } from "./model.ts";

/** Where each tab sits on the strip: [from, to) columns. */
export function stripSpans(st: TabsState): { id: string; from: number; to: number }[] {
  let x = 1;
  return st.spec.tabs.map((t, i) => {
    const from = x;
    x += width(`${i + 1}`) + 1 + width(t.title) + 2;
    return { id: t.id, from, to: x - 2 };
  });
}

export function strip(st: TabsState, w: number, theme: Theme): Row {
  const k = theme.tokens;
  const segs: Seg[] = [{ t: " " }];
  st.spec.tabs.forEach((t, i) => {
    const on = t.id === st.active;
    segs.push({ t: `${i + 1}`, fg: k.key });
    segs.push({ t: " " });
    segs.push(on ? { t: t.title, fg: k.section, bold: true, underline: true } : { t: t.title, fg: k.desc });
    if (i < st.spec.tabs.length - 1) segs.push({ t: "  " });
  });
  return fit(segs, w, bgOf(theme));
}

export function render(st: TabsState, size: Size, theme: Theme): KindView {
  const t = st.spec.tabs.find((x) => x.id === st.active);
  const bg = bgOf(theme);
  const body = bodySize(size);
  const rule: Row = fit([{ t: "─".repeat(size.w), fg: theme.tokens.border }], size.w, bg);
  if (!t) return { rows: [strip(st, size.w, theme), rule], hit: () => null };
  const view = kindOfTab(t).render(st.kids[t.id] as never, body, theme);
  const spans = stripSpans(st);
  return {
    rows: [strip(st, size.w, theme), rule, ...view.rows],
    hit(line, x): Action | null {
      if (line === 0) {
        const hit = spans.find((s) => x >= s.from && x < s.to);
        return hit ? { type: "tab", id: hit.id } : null;
      }
      return line >= 2 ? view.hit(line - 2, x) : null;
    },
  };
}
