// An app that redraws its whole body on `j`/`k`, through function components like every plugin
// window (key_growth.test.ts). Run with `opentui-nvim app`: no node_modules next to it.
import { AppWindow, useAppKeys } from "opentui-nvim/app";
import { Line } from "opentui-nvim/ui";
import { useState } from "react";

function Growth() {
  const [n, setN] = useState(0);
  const keys = [
    { key: "j", desc: "down", run: () => setN((x) => x + 1) },
    { key: "k", desc: "up", run: () => setN((x) => x - 1) },
  ];
  const legend = useAppKeys(keys);
  return (
    <AppWindow legend={legend}>
      {(inner) => (
        <box flexDirection="column">
          {Array.from({ length: inner.h }, (_, i) => (
            <Line key={i} tc row={[{ t: `row ${i} ` }, { t: `cursor ${n} `, fg: "#94A3B8" }]} />
          ))}
        </box>
      )}
    </AppWindow>
  );
}

export default function main() {
  return <Growth />;
}
