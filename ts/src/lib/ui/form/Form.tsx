// Form as a React component: keys and the mouse go to the reducer, the rows are drawn.
import { useMemo } from "react";
import { useTheme } from "../../theme.ts";
import { Line } from "../../ui.tsx";
import { type DialogProps, useDialog } from "../useDialog.ts";
import { type FormAction, type FormSpec, type FormState, initState, legendOf, reduce } from "./model.ts";
import { render } from "./view.ts";

export function Form({ spec, size, ...p }: DialogProps<FormSpec>) {
  const theme = useTheme();
  const { state, dispatch } = useDialog<FormState, FormAction>(() => initState(spec), reduce, legendOf, p);
  const view = useMemo(() => render(state, size, theme), [state, size, theme]);
  return (
    <>
      {view.rows.map((r, i) => {
        const index = view.hits[i] ?? -1;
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
