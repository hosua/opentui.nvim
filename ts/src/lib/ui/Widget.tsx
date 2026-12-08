// Any window body as a React component: keys and the mouse go to the Kind's reducer, its rows are
// drawn, the legend is published when it changes, and a preview request fires after a debounce.
// All behaviour is in the Kind (model.ts, view.ts of the widget); this only wires it up.
import { useKeyboard } from "@opentui/react";
import { useCallback, useEffect, useMemo, useReducer, useRef } from "react";
import { keyName } from "../keys.ts";
import type { PriorityItem } from "../legend.ts";
import { useTheme } from "../theme.ts";
import { Line } from "../ui.tsx";
import type { AnyEffect } from "./common.ts";
import type { Action } from "./kind.ts";
import { windowKind } from "./kinds.ts";
import type { DialogApi } from "./useDialog.ts";

/** How long the cursor rests on a row before its preview is asked for. */
export const PREVIEW_DEBOUNCE_MS = 120;

export interface WidgetProps {
  spec: { kind: string; preview?: unknown };
  size: { w: number; h: number };
  onEffect: (e: AnyEffect) => void;
  onLegend?: (items: PriorityItem[]) => void;
  apiRef?: { current: DialogApi | null };
  /** False hands the keyboard to something on top. */
  active?: boolean;
  debounce?: number;
}

export function Widget({ spec, size, onEffect, onLegend, apiRef, active = true, debounce = PREVIEW_DEBOUNCE_MS }: WidgetProps) {
  const theme = useTheme();
  const kind = useMemo(() => windowKind(spec), [spec]);
  const effectsRef = useRef<AnyEffect[]>([]);
  const [state, dispatch] = useReducer(
    (s: unknown, a: Action) => {
      const r = kind.reduce(s as never, a);
      effectsRef.current.push(...r.effects);
      return r.state;
    },
    undefined as unknown,
    () => kind.init(spec as never, size),
  );
  const stateRef = useRef(state);
  stateRef.current = state;

  // Effects run after the state they came from is committed, never inside the reducer.
  useEffect(() => {
    for (const e of effectsRef.current.splice(0)) onEffect(e);
  });
  // The kind was built for this size; only a change (a resize) is told to it.
  const sized = useRef({ w: size.w, h: size.h });
  useEffect(() => {
    if (sized.current.w === size.w && sized.current.h === size.h) return;
    sized.current = { w: size.w, h: size.h };
    dispatch({ type: "size", size: { w: size.w, h: size.h } });
  }, [size.w, size.h]);
  useEffect(() => {
    if (apiRef) apiRef.current = { dispatch: dispatch as unknown as DialogApi["dispatch"] };
    return () => {
      if (apiRef) apiRef.current = null;
    };
  }, [apiRef]);

  const legend = useMemo(() => kind.legend(state as never), [kind, state]);
  const legendKey = JSON.stringify(legend);
  // biome-ignore lint/correctness/useExhaustiveDependencies: legendKey is the content of legend
  useEffect(() => {
    onLegend?.(legend);
  }, [legendKey]);

  const token = kind.pending(state as never);
  useEffect(() => {
    if (token === undefined) return;
    const t = setTimeout(() => dispatch({ type: "fire", token }), debounce);
    return () => clearTimeout(t);
  }, [token, debounce]);

  useKeyboard((e) => {
    if (!active) return;
    const k = keyName(e);
    if (k) dispatch({ type: "key", key: k });
  });

  const view = useMemo(() => kind.render(state as never, size, theme), [kind, state, size, theme]);
  const click = useCallback(
    (i: number, x: number) => {
      // a window stacked on this one has the mouse too: a click behind it is not for this window
      if (!active) return;
      const a = view.hit(i, x);
      if (a) dispatch(a);
    },
    [view, active],
  );
  const wheel = (dir: string | undefined) => active && dispatch({ type: "key", key: dir === "up" ? "k" : "j" });
  return (
    <>
      {view.rows.map((r, i) => (
        <box
          key={i}
          height={1}
          flexShrink={0}
          onMouseDown={(e) => click(i, e.x - (e.currentTarget?.x ?? 0))}
          onMouseScroll={(e) => wheel(e.scroll?.direction)}
        >
          <Line row={r} tc={theme.truecolor} />
        </box>
      ))}
    </>
  );
}
