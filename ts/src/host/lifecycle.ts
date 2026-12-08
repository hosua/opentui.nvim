// A window process lives as long as the Neovim that started it. A normal close ends it from the
// inside (`closing`, then the renderer is destroyed). When Neovim is killed, crashes or drops the
// channel there is nobody to tell: the pty hang-up usually ends the process, but a channel that is
// closed while the pty stays open (or a pty an unresponsive Neovim still holds) would leave a
// window that draws forever and answers no key. Bun has no PR_SET_PDEATHSIG, so the end of the
// RPC connection is the signal.

/** How long the renderer gets to leave the alternate screen before the process ends. */
export const EXIT_GRACE_MS = 50;

/**
 * The function to pass as `openRpc`'s `onDisconnect`: restores the terminal and ends the process
 * with exit code 1 (Lua shows "the window process stopped" when it is still there to hear it).
 * `getRenderer` is read when the connection drops, because the renderer is created after the rpc.
 */
export function exitWhenNeovimGoes(
  getRenderer: () => { destroy(): void } | undefined,
  process_: { exitCode?: number | string | null; exit(code?: number): unknown } = process,
): () => void {
  let done = false;
  return () => {
    if (done) return;
    done = true;
    // the renderer's own destroy ends `host` and `app` normally (exit 0): this keeps the code at 1
    process_.exitCode = 1;
    try {
      getRenderer()?.destroy();
    } catch {
      /* already gone */
    }
    setTimeout(() => process_.exit(1), EXIT_GRACE_MS);
  };
}
