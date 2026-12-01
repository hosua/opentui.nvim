import { afterEach, expect, test } from "bun:test";
import { mkdtempSync, readFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { testRender } from "@opentui/react/test-utils";
import { act } from "react";
import type { Nav } from "opentui-nvim/nav";
import { useListNav, usePublishLegend } from "opentui-nvim/ui";

(globalThis as { IS_REACT_ACT_ENVIRONMENT?: boolean }).IS_REACT_ACT_ENVIRONMENT = true;
let open: { renderer: { destroy(): void } } | null = null;
afterEach(() => open?.renderer.destroy());

function Widget({ onNav }: { onNav: (n: Nav) => void }) {
  usePublishLegend([["j/k", "move"]]);
  const { nav } = useListNav({ total: 10, page: 5, matches: () => [] });
  onNav(nav);
  return <text>{`cursor ${nav.cursor}`}</text>;
}

test("hooks from opentui-nvim/ui run on the plugin's React", async () => {
  const file = join(mkdtempSync(join(tmpdir(), "otn-")), "legend");
  process.env.OPENTUI_NVIM_LEGEND = file;
  let last = -1;
  const setup = await testRender(<Widget onNav={(n) => { last = n.cursor; }} />, { width: 30, height: 4 });
  open = setup;
  await act(async () => { await setup.renderOnce(); });
  await act(async () => { setup.mockInput.pressKey("j"); });
  await act(async () => { await setup.renderOnce(); });
  expect(setup.captureCharFrame()).toContain("cursor 1");
  expect(last).toBe(1);
  expect(readFileSync(file, "utf8")).toBe('[["j/k","move"]]\n');
});
