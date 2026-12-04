// A page viewer on MdView: links open pages, H and L walk the history. Used by tests/live/ui_wave_e.sh.
import { AppWindow, MdView, type PriorityItem, useApp } from "opentui-nvim";
import { useState } from "react";

const PAGES: Record<string, string> = {
  "a.md": "# Page A\n\nGo to [page b](b.md) or [page c](c.md).\n\n```lua\nlocal x = 1 -- code\n```\n\n- one\n- two with `code`",
  "b.md": "# Page B\n\nBack to [page a](a.md).",
  "c.md": "# Page C\n\nNothing more here.",
};

function Viewer() {
  const app = useApp();
  const [stack, setStack] = useState({ past: [] as string[], at: "a.md", future: [] as string[] });
  const [legend, setLegend] = useState<PriorityItem[]>([]);
  const go = (to: string) => setStack((s) => ({ past: [...s.past, s.at], at: to, future: [] }));
  return (
    <AppWindow legend={legend}>
      {(inner) => (
        <MdView
          content={PAGES[stack.at] ?? "# Not found"}
          title={stack.at}
          legend={false}
          truecolor
          header={false}
          size={inner}
          onQuit={() => app.close("quit")}
          onLegend={setLegend}
          onLink={(l) => go(l.href)}
          history={{
            canBack: stack.past.length > 0,
            canForward: stack.future.length > 0,
            onBack: () => setStack((s) => ({ past: s.past.slice(0, -1), at: s.past.at(-1) as string, future: [s.at, ...s.future] })),
            onForward: () => setStack((s) => ({ past: [...s.past, s.at], at: s.future[0] as string, future: s.future.slice(1) })),
          }}
        />
      )}
    </AppWindow>
  );
}

export default function main() {
  return <Viewer />;
}
