// SectionList as a React component: wires keys and the mouse to the reducer and draws the rows.
// All behaviour is in model.ts and view.ts.
import { useKeyboard } from "@opentui/react";
import { useCallback, useEffect, useMemo, useReducer, useRef } from "react";
import { keyName } from "../../keys.ts";
import type { PriorityItem } from "../../legend.ts";
import { useTheme } from "../../theme.ts";
import { Line } from "../../ui.tsx";
import { listLegend } from "./keytable.ts";
import { type Action, type Effect, initState, type ListSpec, type ListState, reduce } from "./model.ts";
import { render } from "./view.ts";

export interface SectionListApi {
  /** Send an action from outside (a patch from Lua). */
  dispatch(a: Action): void;
}

export interface SectionListProps {
  spec: ListSpec;
  size: { w: number; h: number };
  /** Called for every effect the reducer asks for: an event for Lua, or quit. */
  onEffect: (e: Effect, state: ListState) => void;
  /** The legend of the current mode, whenever it changes. */
  onLegend?: (items: PriorityItem[]) => void;
  /** Gets the dispatcher once, so the host can feed patches in. */
  apiRef?: { current: SectionListApi | null };
  /** False hands the keyboard to something on top. */
  active?: boolean;
}

export function SectionList({ spec, size, onEffect, onLegend, apiRef, active = true }: SectionListProps) {
  const theme = useTheme();
  const effectsRef = useRef<Effect[]>([]);
  const [state, dispatch] = useReducer(
    (s: ListState, a: Action) => {
      const r = reduce(s, a);
      effectsRef.current.push(...r.effects);
      return r.state;
    },
    undefined as unknown as ListState,
    () => initState(spec, size.h),
  );
  const stateRef = useRef(state);
  stateRef.current = state;

  // Effects run after the state they came from is committed, never inside the reducer.
  useEffect(() => {
    const todo = effectsRef.current.splice(0);
    for (const e of todo) onEffect(e, state);
  });
  useEffect(() => {
    dispatch({ type: "page", rows: size.h });
  }, [size.h]);
  useEffect(() => {
    if (apiRef) apiRef.current = { dispatch };
    return () => {
      if (apiRef) apiRef.current = null;
    };
  }, [apiRef]);

  const { searching, query } = state.nav;
  const ranging = state.range !== undefined;
  const onRow = state.cursor.row !== undefined;
  const legend = useMemo(
    () => listLegend(state.spec, { searching, query }, ranging, onRow),
    [searching, query, state.spec, ranging, onRow],
  );
  const legendKey = JSON.stringify(legend);
  // biome-ignore lint/correctness/useExhaustiveDependencies: legendKey is the content of legend
  useEffect(() => {
    onLegend?.(legend);
  }, [legendKey]);

  useKeyboard((e) => {
    if (!active) return;
    const k = keyName(e);
    if (k) dispatch({ type: "key", key: k });
  });

  const view = useMemo(() => render(state, size, theme), [state, size, theme]);
  const click = useCallback(
    (i: number, x: number) => {
      const pair = view.hits[i];
      const stop = pair && (view.cols === 2 && x >= view.colW + 2 ? pair[1] : pair[0]);
      if (!stop) return;
      const cur = stateRef.current.cursor;
      dispatch({ type: "click", stop, select: stop.row !== undefined && cur.row === stop.row && cur.section === stop.section });
    },
    [view],
  );
  const wheel = (dir: string | undefined) => dispatch({ type: "key", key: dir === "up" ? "k" : "j" });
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
