// A headless app that changes its window's footer legend, for tests/smoke/legend_smoke.sh.
import { publishLegend } from "opentui-nvim/legend";

console.log("legend app up");
publishLegend([["a", "first mode"]]);
setTimeout(() => publishLegend([["z", "second mode"], ["esc", "back"]]), 4000);
setInterval(() => {}, 1000);
