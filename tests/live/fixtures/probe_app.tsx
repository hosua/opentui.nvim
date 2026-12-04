import { AppWindow, type AppKey, useApp, useAppKeys } from "opentui-nvim/app";
import { fit } from "opentui-nvim/rows";
import { Line } from "opentui-nvim/ui";
import { useState } from "react";

function P({ args }: { args: Record<string, unknown> }) {
  const app = useApp();
  const [res, setRes] = useState("none");
  const [n, setN] = useState(0);
  const show = (p: Promise<unknown>) =>
    p.then((r) => setRes("OK " + JSON.stringify(r))).catch((e: Error) => setRes("ERR " + e.message.slice(0, 90)));
  const c = (h: string, payload?: unknown, ms?: number) => show(app.call(h, payload, ms));
  const keys: AppKey[] = [
    { key: "1", desc: "ok", run: () => c("ok", { a: 1 }) },
    { key: "2", desc: "throw", run: () => c("throw") },
    { key: "3", desc: "nope", run: () => c("nope") },
    { key: "4", desc: "fn", run: () => c("fn") },
    { key: "5", desc: "cyc", run: () => c("cyc") },
    { key: "6", desc: "slow", run: () => c("slow") },
    { key: "7", desc: "busy", run: () => c("busy") },
    { key: "8", desc: "big", run: () => show(app.resize(500, 500)) },
    { key: "9", desc: "tiny", run: () => show(app.resize(1, 1)) },
    { key: "k", desc: "crash", run: () => { void app.call("slow"); setTimeout(() => process.exit(3), 300); } },
    { key: "x", desc: "exit", run: () => { setTimeout(() => process.exit(3), 100); } },
    { key: "e", desc: "throw async", run: () => { void app.call("slow"); setTimeout(() => { throw new Error("app exploded"); }, 300); } },
    { key: "i", desc: "proto", run: () => c("__index") },
    { key: "p", desc: "tick", run: () => setN(n + 1) },
  ];
  const legend = useAppKeys(keys);
  const t = app.theme.tokens;
  return (
    <AppWindow legend={legend}>
      {(inner) => (
        <>
          <Line tc={app.theme.truecolor} row={fit([{ t: ` res: ${res}`, fg: t.fg }], inner.w)} />
          <Line tc={app.theme.truecolor} row={fit([{ t: ` ticks: ${n} size: ${inner.w}x${inner.h} args: ${JSON.stringify(args)}`, fg: t.fg }], inner.w)} />
        </>
      )}
    </AppWindow>
  );
}
export default function main(args: Record<string, unknown>) { return <P args={args} />; }
