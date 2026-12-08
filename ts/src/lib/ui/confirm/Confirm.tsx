// Confirm as a React component: keys and the mouse go to the reducer, the rows are drawn.
import { useEffect, useMemo } from "react";
import { useTheme } from "../../theme.ts";
import { Line } from "../../ui.tsx";
import { type DialogProps, useDialog } from "../useDialog.ts";
import { type ConfirmAction, type ConfirmSpec, type ConfirmState, initState, legendOf, reduce } from "./model.ts";
import { render } from "./view.ts";

export function Confirm({ spec, size, ...p }: DialogProps<ConfirmSpec>) {
  const theme = useTheme();
  const { state, dispatch } = useDialog<ConfirmState, ConfirmAction>(
    () => initState(spec, size.h),
    reduce,
    (s) => legendOf(s.spec, s.page),
    p,
  );
  // the window was resized: the lines share its rows with the choices
  useEffect(() => {
    dispatch({ type: "page", rows: size.h });
  }, [size.h, dispatch]);
  const view = useMemo(() => render(state, size, theme), [state, size, theme]);
  return (
    <>
      {view.rows.map((r, i) => {
        const index = view.choiceRows.indexOf(i);
        return (
          <box
            key={i}
            height={1}
            flexShrink={0}
            onMouseDown={() => p.active !== false && index >= 0 && dispatch({ type: "click", index, select: state.cursor === index })}
          >
            <Line row={r} tc={theme.truecolor} />
          </box>
        );
      })}
    </>
  );
}
