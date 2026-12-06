// An app that shows the last `files` event it heard: the driver's `emit` step is tested with it.
import { useState } from "react";
import { AppWindow, useAppEvent, useAppKeys } from "opentui-nvim/app";

export default function main() {
  const [last, setLast] = useState("nothing");
  useAppEvent<{ count: number } | null>("files", (p) => setLast(p ? `${p.count} files` : "none"));
  const legend = useAppKeys([]);
  return <AppWindow legend={legend}>{() => <text>{`heard: ${last}`}</text>}</AppWindow>;
}
