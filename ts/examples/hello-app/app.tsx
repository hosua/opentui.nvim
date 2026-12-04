// A tiny ui.app: shows its args, calls a Lua handler, hears an event from Lua, retitles itself,
// asks for a bigger window and writes a log line. `:OpenTUI demo app` opens it; the Lua side is
// lua/opentui/demo.lua. It imports only what any plugin app may import.
import { AppWindow, type AppKey, useApp, useAppEvent, useAppKeys } from "opentui-nvim/app";
import { fit, type Row } from "opentui-nvim/rows";
import { Line } from "opentui-nvim/ui";
import { useState } from "react";

interface Args {
  greeting?: string;
}

function Hello({ args }: { args: Args }) {
  const app = useApp();
  const [reply, setReply] = useState("(none yet)");
  const [heard, setHeard] = useState<string[]>([]);
  const [clicks, setClicks] = useState(0);
  const [big, setBig] = useState(false);
  const [error, setError] = useState<string | null>(null);

  useAppEvent("ping", (p) => setHeard((h) => [...h, JSON.stringify(p)].slice(-3)));

  const ask = (handler: string) => {
    setError(null);
    app
      .call(handler, { from: "app", n: clicks })
      .then((r) => setReply(JSON.stringify(r)))
      .catch((e: Error) => setError(e.message));
  };
  const keys: AppKey[] = [
    { key: "c", desc: "call greet", run: () => ask("greet") },
    { key: "x", desc: "call unknown", run: () => ask("nope"), priority: 2 },
    {
      key: "t",
      desc: "retitle",
      run: () => {
        setClicks(clicks + 1);
        app.setTitle(`Hello app (${clicks + 1})`);
      },
      priority: 2,
    },
    {
      key: "r",
      desc: "resize",
      run: () => {
        setBig(!big);
        void app.resize(big ? 50 : 72, big ? 12 : 16).catch((e: Error) => setError(e.message));
      },
      priority: 3,
    },
    { key: "l", desc: "log", run: () => app.log("info", `hello app: ${clicks} retitles`), priority: 3 },
  ];
  const legend = useAppKeys(keys);

  const t = app.theme.tokens;
  const rows = (w: number): Row[] =>
    [
      [{ t: ` ${args.greeting ?? "Hello from a ui.app"}`, fg: t.title, bold: true }],
      [{ t: ` args: ${JSON.stringify(args)}`, fg: t.desc }],
      [],
      [{ t: " reply: ", fg: t.desc }, { t: reply, fg: t.ok }],
      [{ t: " error: ", fg: t.desc }, { t: error ?? "none", fg: error ? t.danger : t.desc }],
      [{ t: " heard: ", fg: t.desc }, { t: heard.length ? heard.join("  ") : "nothing yet", fg: t.fg }],
      [{ t: ` focused: ${app.focused ? "yes" : "no"}`, fg: t.desc }],
    ].map((r) => fit(r, w, app.theme.transparent ? undefined : t.bg));

  return (
    <AppWindow legend={legend}>
      {(inner) => (
        <>
          {rows(inner.w)
            .slice(0, inner.h)
            .map((r, i) => (
              <Line key={i} row={r} tc={app.theme.truecolor} />
            ))}
        </>
      )}
    </AppWindow>
  );
}

export default function main(args: Args) {
  return <Hello args={args} />;
}
