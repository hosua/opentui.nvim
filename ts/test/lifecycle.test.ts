// What a window process does when Neovim goes away.
import { describe, expect, test } from "bun:test";
import { EXIT_GRACE_MS, exitWhenNeovimGoes } from "../src/host/lifecycle.ts";

const sleep = (ms: number) => new Promise((r) => setTimeout(r, ms));

/** A stand-in for `process`: records what the process would have done. */
function fakeProcess(calls: string[]) {
  return {
    exitCode: undefined as number | string | null | undefined,
    exit(code?: number) {
      calls.push(`exit ${code}`);
    },
  };
}

describe("exitWhenNeovimGoes", () => {
  test("restores the terminal, marks the exit code 1, then ends the process with code 1, once", async () => {
    const calls: string[] = [];
    const proc = fakeProcess(calls);
    const lost = exitWhenNeovimGoes(() => ({ destroy: () => calls.push(`destroy (exitCode ${proc.exitCode})`) }), proc);
    lost();
    lost();
    expect(calls).toEqual(["destroy (exitCode 1)"]);
    await sleep(EXIT_GRACE_MS + 40);
    expect(calls).toEqual(["destroy (exitCode 1)", "exit 1"]);
  });

  test("still exits when the renderer does not exist yet or throws on destroy", async () => {
    const calls: string[] = [];
    exitWhenNeovimGoes(() => undefined, fakeProcess(calls))();
    exitWhenNeovimGoes(
      () => ({
        destroy: () => {
          throw new Error("gone");
        },
      }),
      fakeProcess(calls),
    )();
    await sleep(EXIT_GRACE_MS + 40);
    expect(calls).toEqual(["exit 1", "exit 1"]);
  });
});
