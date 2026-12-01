// A tiny plugin app: runs under `opentui-nvim run`, with no node_modules next to it.
import { createCliRenderer } from "@opentui/core";
import { KeymapProvider } from "@opentui/keymap/react";
import { createRoot, useKeyboard } from "@opentui/react";
import { blue400, keyName, NAV } from "opentui-nvim";
import { Legend } from "opentui-nvim/ui";

function App({ args }: { args: string[] }) {
  useKeyboard((e) => {
    if (keyName(e) === "q") process.exit(0);
  });
  return (
    <box flexDirection="column">
      <text fg={blue400}>{`fixture app args=${JSON.stringify(args)} provider=${typeof KeymapProvider}`}</text>
      <Legend items={NAV} width={80} tc />
    </box>
  );
}

const renderer = await createCliRenderer({ exitOnCtrlC: true });
createRoot(renderer).render(<App args={process.argv.slice(2)} />);
