// The React glue every dialog widget shares: a reducer whose effects run after the state they
// came from is committed, a dispatcher the host feeds patches through, the legend published
// whenever it changes, and the keyboard.
import { useKeyboard } from "@opentui/react";
import { useEffect, useReducer } from "react";
import { fromNvimKey, keyName } from "../keys.ts";
import type { PriorityItem } from "../legend.ts";
import type { AnyEffect, PatchOp } from "./common.ts";

export interface DialogApi {
  /** Feed a patch from Lua in. */
  // A method, so SectionList's wider dispatcher fits the same slot.
  dispatch(a: { type: "patch"; ops: PatchOp[] }): void;
}

export interface DialogProps<Spec> {
  spec: Spec;
  size: { w: number; h: number };
  onEffect: (e: AnyEffect) => void;
  onLegend?: (items: PriorityItem[]) => void;
  apiRef?: { current: DialogApi | null };
  /** False hands the keyboard to something on top. */
  active?: boolean;
  /**
   * The spec's `keys` table, on every dialog kind: a press sends `{ action: "key", value: action }`
   * to Lua before the dialog's own handling, and each key joins the legend before its last entry.
   */
  keys?: readonly DialogKey[];
}

export interface DialogKey {
  key: string;
  desc: string;
  action: string;
  priority?: number;
}

/** The legend with the spec's keys before its last entry (the cancel or close key). */
export function withKeys(items: PriorityItem[], keys: readonly DialogKey[] | undefined): PriorityItem[] {
  if (!keys || keys.length === 0) return items;
  const extra = keys.map((k) => ({ key: k.key, desc: k.desc, priority: k.priority ?? 1 }));
  return [...items.slice(0, -1), ...extra, ...items.slice(-1)];
}

type Reduced<S> = { state: S; effects: AnyEffect[] };

export function useDialog<S, A extends { type: string }>(
  init: () => S,
  reduce: (s: S, a: A) => Reduced<S>,
  legend: (s: S) => PriorityItem[],
  p: Pick<DialogProps<unknown>, "onEffect" | "onLegend" | "apiRef" | "active" | "keys">,
): { state: S; dispatch: (a: A) => void } {
  // The effects of the last action travel with the state, so a pure reducer stays pure and an
  // action that changes nothing (a submit) still gets its effects run.
  const [held, dispatch] = useReducer(
    (h: { s: S; fx: AnyEffect[]; n: number }, a: A) => {
      const r = reduce(h.s, a);
      return { s: r.state, fx: r.effects, n: h.n + 1 };
    },
    undefined,
    () => ({ s: init(), fx: [] as AnyEffect[], n: 0 }),
  );
  const state = held.s;
  // biome-ignore lint/correctness/useExhaustiveDependencies: held.n counts the actions
  useEffect(() => {
    for (const e of held.fx) p.onEffect(e);
  }, [held.n]);
  const { apiRef } = p;
  useEffect(() => {
    if (apiRef) apiRef.current = { dispatch: dispatch as unknown as DialogApi["dispatch"] };
    return () => {
      if (apiRef) apiRef.current = null;
    };
  }, [apiRef]);
  const items = withKeys(legend(state), p.keys);
  const key = JSON.stringify(items);
  // biome-ignore lint/correctness/useExhaustiveDependencies: key is the content of items
  useEffect(() => {
    p.onLegend?.(items);
  }, [key]);
  useKeyboard((e) => {
    if (p.active === false) return;
    const k = keyName(e);
    if (!k) return;
    const own = p.keys?.find((x) => fromNvimKey(x.key) === k);
    if (own) return p.onEffect({ type: "event", event: { action: "key", value: own.action } });
    dispatch({ type: "key", key: k } as unknown as A);
  });
  return { state, dispatch };
}
