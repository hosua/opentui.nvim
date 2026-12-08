// rpc.ts against a scripted msgpack-RPC server standing in for Neovim ("fake Neovim", level 6):
// the handshake, requests and notifications in both directions, session filtering, and what
// happens when the server goes away.
import { afterEach, describe, expect, test } from "bun:test";
import { mkdtempSync, rmSync } from "node:fs";
import { createServer, type Server, type Socket } from "node:net";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { decodeMultiStream, encode } from "@msgpack/msgpack";
import { PROTOCOL } from "../src/lib/protocol.ts";
import { connectRpc, noRpc, openRpc } from "../src/lib/rpc.ts";

type Call = { id: number | null; method: string; args: unknown[] };

class FakeNvim {
  server: Server;
  sock: Socket | null = null;
  calls: Call[] = [];
  /** Answers per method; default is `null`. */
  answers: Record<string, (args: unknown[]) => unknown> = {};
  /** Methods that are never answered. */
  silent = new Set<string>();
  dir = mkdtempSync(join(tmpdir(), "otn-rpc-"));
  path = join(this.dir, "nvim.sock");
  waiters: (() => void)[] = [];

  constructor() {
    this.server = createServer((s) => {
      this.sock = s;
      (async () => {
        async function* chunks() {
          for await (const c of s) yield c as Uint8Array;
        }
        try {
          for await (const m of decodeMultiStream(chunks())) {
            const msg = m as unknown[];
            if (msg[0] === 0) {
              this.calls.push({ id: msg[1] as number, method: msg[2] as string, args: msg[3] as unknown[] });
              if (this.silent.has(msg[2] as string)) continue;
              const ans = this.answers[msg[2] as string]?.(msg[3] as unknown[]);
              if (!(ans instanceof Error)) s.write(encode([1, msg[1], null, ans ?? null]));
              else s.write(encode([1, msg[1], [0, ans.message], null]));
            } else if (msg[0] === 2) this.calls.push({ id: null, method: msg[1] as string, args: msg[2] as unknown[] });
            for (const w of this.waiters.splice(0)) w();
          }
        } catch {}
      })();
    });
  }
  listen = () => new Promise<void>((r) => this.server.listen(this.path, r));
  push(session: string, name: string, payload: object, v = 1) {
    this.sock?.write(encode([2, "opentui", [{ v, session, name, payload }]]));
  }
  async until(pred: () => boolean) {
    while (!pred()) await new Promise<void>((r) => this.waiters.push(r));
  }
  stop() {
    this.sock?.destroy();
    this.server.close();
    rmSync(this.dir, { recursive: true, force: true });
  }
}

let nvim: FakeNvim | null = null;
afterEach(() => {
  nvim?.stop();
  nvim = null;
});

async function start() {
  nvim = new FakeNvim();
  nvim.answers.nvim_get_api_info = () => [7, {}];
  await nvim.listen();
  return nvim;
}

describe("rpc", () => {
  test("handshake: learns its channel id and names itself with the session", async () => {
    const n = await start();
    const rpc = await connectRpc(n.path, "s-9");
    expect(rpc.live).toBe(true);
    expect(rpc.chan).toBe(7);
    const info = n.calls.find((c) => c.method === "nvim_set_client_info");
    expect(info?.args[0]).toBe("opentui-nvim");
    expect((info?.args[4] as { session: string } | undefined)?.session).toBe("s-9");
    rpc.close();
  });

  test("request goes through nvim_exec_lua to opentui.rpc.dispatch with one envelope and returns the answer", async () => {
    const n = await start();
    n.answers.nvim_exec_lua = () => ({ ok: true });
    const rpc = await connectRpc(n.path, "s-1");
    const answer = await rpc.request("hello", { protocol: PROTOCOL, binary_version: "x", kind: "list", chan: 7 });
    expect(answer).toEqual({ ok: true });
    const call = n.calls.find((c) => c.method === "nvim_exec_lua");
    expect(call?.args[0]).toContain("require('opentui.rpc').dispatch(...)");
    expect(call?.args[1]).toEqual([
      { v: 1, session: "s-1", name: "hello", payload: { protocol: 1, binary_version: "x", kind: "list", chan: 7 } },
    ]);
    rpc.close();
  });

  test("a Lua error rejects the request with its message", async () => {
    const n = await start();
    n.answers.nvim_exec_lua = () => new Error("boom");
    const rpc = await connectRpc(n.path, "s-1");
    await expect(rpc.request("event", { action: "x" })).rejects.toThrow("boom");
    rpc.close();
  });

  test("notify is a notification (no id) and pending() drains to idle", async () => {
    const n = await start();
    const rpc = await connectRpc(n.path, "s-1");
    rpc.notify("event", { action: "marks", marked: [] });
    await n.until(() => n.calls.some((c) => c.id === null && c.method === "nvim_exec_lua"));
    const p = rpc.request("event", { action: "select" });
    expect(rpc.pending()).toBe(1);
    await p;
    await rpc.idle();
    expect(rpc.pending()).toBe(0);
    rpc.close();
  });

  test("messages from Lua reach the handler of their name, only for this session and protocol version", async () => {
    const n = await start();
    const rpc = await connectRpc(n.path, "mine");
    const got: unknown[] = [];
    const off = rpc.on("patch", (p) => got.push(p));
    n.push("other", "patch", { ops: ["foreign"] });
    n.push("mine", "patch", { ops: ["wrong version"] }, 2);
    n.push("mine", "theme", { not: "subscribed" });
    n.push("mine", "patch", { ops: ["ok"] });
    await new Promise((r) => setTimeout(r, 50));
    expect(got).toEqual([{ ops: ["ok"] }]);
    off();
    n.push("mine", "patch", { ops: ["after off"] });
    await new Promise((r) => setTimeout(r, 30));
    expect(got).toHaveLength(1);
    rpc.close();
  });

  test("a request that gets no answer times out, and the socket closing rejects what is pending", async () => {
    const n = await start();
    n.silent.add("nvim_exec_lua");
    const rpc = await connectRpc(n.path, "s-1");
    await expect(rpc.request("event", { action: "x" }, 30)).rejects.toThrow("timed out");
    const rpc2 = await connectRpc(n.path, "s-2");
    n.server.close();
    n.sock?.destroy();
    await expect(rpc2.request("event", { action: "y" }, 2000)).rejects.toThrow();
    rpc.close();
    rpc2.close();
  });

  test("standalone: no $NVIM gives a rpc whose notify is silent and request rejects", async () => {
    const rpc = await openRpc({});
    expect(rpc.live).toBe(false);
    rpc.notify("event", { action: "x" });
    await expect(rpc.request("hello", {})).rejects.toThrow("not running inside Neovim");
    expect(noRpc().pending()).toBe(0);
    await noRpc().idle();
  });

  test("onDisconnect runs once when Neovim goes away, and not for our own close()", async () => {
    const n = await start();
    let lost = 0;
    const rpc = await connectRpc(n.path, "s-1", 5000, () => lost++);
    n.sock?.destroy();
    await new Promise((r) => setTimeout(r, 50));
    expect(lost).toBe(1);
    rpc.close();
    await new Promise((r) => setTimeout(r, 30));
    expect(lost).toBe(1);

    const n2 = new FakeNvim();
    n2.answers.nvim_get_api_info = () => [7, {}];
    await n2.listen();
    let lost2 = 0;
    const mine = await connectRpc(n2.path, "s-2", 5000, () => lost2++);
    mine.close();
    await new Promise((r) => setTimeout(r, 50));
    expect(lost2).toBe(0);
    n2.stop();
  });

  test("a write after Neovim is gone does not raise: the close is how the process finds out", async () => {
    const n = await start();
    let lost = 0;
    const rpc = await connectRpc(n.path, "s-1", 5000, () => lost++);
    n.sock?.destroy();
    n.server.close();
    for (let i = 0; i < 20; i++) rpc.notify("event", { action: "x" });
    await new Promise((r) => setTimeout(r, 50));
    expect(lost).toBe(1);
    rpc.close();
  });
});
