// Publishes a legend much wider than a narrow window, for tests/smoke/footer_smoke.sh.
import { publishLegend } from "opentui-nvim/legend";

publishLegend([
  ["a", "alpha one"],
  ["b", "bravo two"],
  ["c", "charlie three"],
  ["d", "delta four"],
  ["z", "zulu twenty six"],
  ["x", "close"],
]);
setInterval(() => {}, 1000);
