import { describe, expect, test } from "bun:test";
import { mkdtempSync, readFileSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { LEGEND_ENV, publishLegend } from "../src/lib/legend.ts";

describe("publishLegend", () => {
  test("appends one JSON line per call to the file in the env, and is a no-op without it", () => {
    const dir = mkdtempSync(join(tmpdir(), "otn-leg-"));
    try {
      const file = join(dir, "legend");
      expect(publishLegend([["j", "down"]], {})).toBe(false);
      expect(publishLegend([["j", "down"]], { [LEGEND_ENV]: file })).toBe(true);
      expect(publishLegend([["esc", "back"]], { [LEGEND_ENV]: file })).toBe(true);
      expect(readFileSync(file, "utf8")).toBe('[["j","down"]]\n[["esc","back"]]\n');
      expect(publishLegend([["x", "y"]], { [LEGEND_ENV]: join(dir, "no/such/dir/f") })).toBe(false);
    } finally {
      rmSync(dir, { recursive: true, force: true });
    }
  });
});
