// Which Kind draws a spec: the body for its `kind`, with a preview pane when it asks for one, and
// always the busy line around the whole window.
import { formKind } from "./form/kind.ts";
import type { AnyKind } from "./kind.ts";
import { withPreview } from "./preview/with_preview.ts";
import { listKind } from "./section_list/kind.ts";
import { tableKind } from "./table/kind.ts";
import { tabsKind } from "./tabs/kind.ts";
import { treeKind } from "./tree/kind.ts";
import { withBusy } from "./with_busy.ts";

export const BODY_KINDS = ["list", "table", "tree", "tabs"] as const;

const cache = new Map<string, AnyKind>();

/** The body of a spec (what a tab holds): the kind, plus a preview pane when `preview` is set. */
export function kindFor(spec: { kind: string; preview?: unknown }): AnyKind {
  const key = `${spec.kind}${spec.preview ? "+preview" : ""}`;
  let k = cache.get(key);
  if (!k) {
    const base: AnyKind =
      spec.kind === "list"
        ? listKind
        : spec.kind === "table"
          ? tableKind
          : spec.kind === "tree"
            ? treeKind
            : spec.kind === "form"
              ? formKind
              : tabsKind;
    k = spec.preview && spec.kind !== "tabs" && spec.kind !== "form" ? withPreview(base) : base;
    cache.set(key, k);
  }
  return k;
}

/** The kind of a whole window: the body wrapped in the busy line. */
export const windowKind = (spec: { kind: string; preview?: unknown }): AnyKind => {
  const key = `window:${spec.kind}${spec.preview ? "+preview" : ""}`;
  let k = cache.get(key);
  if (!k) {
    k = withBusy(kindFor(spec));
    cache.set(key, k);
  }
  return k;
};
