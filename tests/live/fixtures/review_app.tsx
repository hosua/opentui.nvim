import { AppWindow, MdView, type PriorityItem, SectionList, Tree, useApp } from "opentui-nvim";
import { useState } from "react";

function Probe({ widget }: { widget: string }) {
  const app = useApp();
  const [legend, setLegend] = useState<PriorityItem[]>([]);
  const [page, visit] = useState("index");
  const [future, remember] = useState("");
  const row = { id: "leaf", label: "Copper leaf" };
  const common = { id: "probe", keys: [], title: "Components" };
  return (
    <AppWindow legend={legend}>
      {(size) => {
        const props = { size, onLegend: setLegend, onEffect: (effect: { type: string }) => {
          if (effect.type === "quit") app.close("quit");
        } };
        if (widget === "tree")
          return <Tree {...props} spec={{ ...common, kind: "tree", rows: [{ id: "root", label: "Copper root", children: [row] }] }} />;
        if (widget === "list")
          return <SectionList {...props} spec={{ ...common, kind: "list", sections: [{ id: "s", title: "Copper section", rows: [row] }] }} />;
        return (
          <MdView
            size={size}
            title={page}
            content={page !== "index" ? `# Destination ${page}` : widget === "long"
              ? Array.from({ length: 50 }, (_, i) => `Paragraph ${i + 1}.`).join("\n\n")
              : "# Contents\n\n[North](north.md) and [South](south.md)"}
            legend={false}
            truecolor
            header={false}
            keys={[{ key: "i", desc: "index", run: () => visit("index") }]}
            onLegend={setLegend}
            onQuit={() => app.close("quit")}
            onLink={(link) => { visit(link.href); remember(""); }}
            history={{
              canBack: page !== "index",
              canForward: page === "index" && !!future,
              onBack: () => { remember(page); visit("index"); },
              onForward: () => visit(future),
            }}
          />
        );
      }}
    </AppWindow>
  );
}

export default function main(args: { widget: string }) {
  return <Probe widget={args.widget} />;
}
