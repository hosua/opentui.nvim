// Input as a React component: keys go to the reducer, the rows are drawn.
import { useMemo } from "react";
import { useTheme } from "../../theme.ts";
import { Line } from "../../ui.tsx";
import { type DialogProps, useDialog } from "../useDialog.ts";
import { type InputAction, type InputSpec, type InputState, initState, legendOf, reduce } from "./model.ts";
import { render } from "./view.ts";

export function Input({ spec, size, ...p }: DialogProps<InputSpec>) {
  const theme = useTheme();
  const { state } = useDialog<InputState, InputAction>(
    () => initState(spec),
    reduce,
    (s) => legendOf(s.spec),
    p,
  );
  const rows = useMemo(() => render(state, size, theme), [state, size, theme]);
  return (
    <>
      {rows.map((r, i) => (
        <box key={i} height={1} flexShrink={0}>
          <Line row={r} tc={theme.truecolor} />
        </box>
      ))}
    </>
  );
}
