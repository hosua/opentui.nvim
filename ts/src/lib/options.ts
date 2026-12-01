// Rows of an options screen. A row is a title plus the values left and right cycle
// through; adding an option means adding one row. Generic over the settings type.
export interface OptionRow<S> {
  id: keyof S & string;
  title: string;
  values: readonly string[];
  get(s: S): string;
  set(s: S, value: string): S;
}

export interface TruecolorSettings {
  /** Draw with 24-bit colour; false snaps every colour to the xterm-256 palette. */
  truecolor: boolean;
}

/** The row every app shares. */
export const TRUECOLOR_ROW: OptionRow<TruecolorSettings> = {
  id: "truecolor",
  title: "Truecolor",
  values: ["True", "False"],
  get: (s) => (s.truecolor ? "True" : "False"),
  set: (s, v) => ({ ...s, truecolor: v === "True" }),
};

/** Next or previous value of a row, wrapping around at both ends. */
export function cycle<S>(s: S, row: OptionRow<S>, dir: 1 | -1): S {
  const i = Math.max(0, row.values.indexOf(row.get(s)));
  const next = row.values[(i + dir + row.values.length) % row.values.length] as string;
  return row.set(s, next);
}
