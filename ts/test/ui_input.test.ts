// Input: editing keys, submit and cancel, validation blocking the submit, completion cycling,
// and the line editor underneath.
import { describe, expect, test } from "bun:test";
import { readFileSync } from "node:fs";
import { join } from "node:path";
import { bufOf, editKey, window } from "../src/lib/ui/edit.ts";
import { blocked, type InputSpec, type InputState, initState, legendOf, reduce, shownError } from "../src/lib/ui/input/model.ts";

const spec = JSON.parse(readFileSync(join(import.meta.dir, "fixtures/input_demo.json"), "utf8")) as InputSpec;
const run = (keys: string[], from: InputState = initState(spec)) => {
  let state = from;
  const effects: { type: string; event?: { action: string; value?: unknown } }[] = [];
  for (const key of keys) {
    const r = reduce(state, { type: "key", key });
    state = r.state;
    effects.push(...(r.effects as never[]));
  }
  return { state, effects };
};
const patch = (state: InputState, path: string, value: unknown) => reduce(state, { type: "patch", ops: [{ path, value }] });

describe("line editor", () => {
  test("insert, backspace, delete and the caret keys work on characters, not bytes", () => {
    let b = bufOf("héllo");
    b = editKey(b, "left") as never;
    b = editKey(b, "backspace") as never;
    expect(b).toEqual({ text: "hélo", pos: 3 });
    b = editKey(b, "x") as never;
    expect(b.text).toBe("hélxo");
    expect(editKey({ text: "ab", pos: 0 }, "delete")).toEqual({ text: "b", pos: 0 });
    expect(editKey({ text: "ab", pos: 1 }, "home")).toEqual({ text: "ab", pos: 0 });
    expect(editKey({ text: "ab", pos: 1 }, "C-e")).toEqual({ text: "ab", pos: 2 });
    expect(editKey({ text: "a b", pos: 1 }, "space")).toEqual({ text: "a  b", pos: 2 });
  });

  test("C-u clears before the caret, C-w removes a word", () => {
    expect(editKey({ text: "one two", pos: 7 }, "C-w")).toEqual({ text: "one ", pos: 4 });
    expect(editKey({ text: "one two", pos: 3 }, "C-u")).toEqual({ text: " two", pos: 0 });
  });

  test("keys that are not editing keys are not handled", () => {
    expect(editKey(bufOf(""), "return")).toBeNull();
    expect(editKey(bufOf(""), "up")).toBeNull();
  });

  test("window scrolls so the caret stays in view", () => {
    expect(window({ text: "abcdefghij", pos: 10 }, 5)).toEqual(["ghij", " ", ""]);
    expect(window({ text: "abcdefghij", pos: 0 }, 5)).toEqual(["", "a", "bcde"]);
  });
});

describe("input reducer", () => {
  test("starts with the default, caret at the end; typing changes the text", () => {
    expect(initState(spec).buf).toEqual({ text: "feature/", pos: 8 });
    expect(run(["a", "b"]).state.buf.text).toBe("feature/ab");
  });

  test("every change asks Lua to validate when the spec has a validator", () => {
    expect(run(["x"]).effects).toEqual([{ type: "event", event: { action: "change", value: "feature/x" } }]);
    expect(run(["x"], initState({ ...spec, has_validate: false })).effects).toEqual([]);
    expect(run(["left"]).effects).toEqual([]);
  });

  test("⏎ submits the text; Esc cancels", () => {
    expect(run(["x", "return"]).effects.at(-1)).toEqual({ type: "event", event: { action: "submit", value: "feature/x" } });
    expect(run(["escape"]).effects).toEqual([{ type: "quit" }]);
  });

  test("a validation error shows under the field and blocks the submit of that text only", () => {
    let st = run(["x"]).state;
    st = patch(st, "error", { text: "feature/x", message: "name taken" }).state;
    expect(shownError(st)).toBe("name taken");
    expect(blocked(st)).toBe(true);
    expect(run(["return"], st).effects).toEqual([]);
    // Typing again lifts the block at once, before the next answer arrives.
    const next = run(["y"], st).state;
    expect(blocked(next)).toBe(false);
    expect(run(["return"], next).effects.at(-1)?.event?.action).toBe("submit");
    // An empty message clears the error.
    expect(shownError(patch(next, "error", { text: next.buf.text, message: "" }).state)).toBeNull();
  });

  test("secret input never completes", () => {
    const s = initState({ ...spec, secret: true });
    expect(reduce(s, { type: "key", key: "tab" }).effects).toEqual([]);
    expect(legendOf({ ...spec, secret: true }).map((i) => i.key)).toEqual(["enter", "esc"]);
  });
});

describe("input completion", () => {
  const complete = (items: string[]) => {
    let st = initState(spec);
    const asked = reduce(st, { type: "key", key: "tab" });
    expect(asked.effects).toEqual([{ type: "event", event: { action: "complete", value: "feature/" } }]);
    st = asked.state;
    // A second Tab while the answer is out does not ask again.
    expect(reduce(st, { type: "key", key: "tab" }).effects).toEqual([]);
    return patch(st, "completions", { base: "feature/", items }).state;
  };

  test("Tab asks Lua once, applies the first candidate, then cycles; Shift-Tab goes back", () => {
    let st = complete(["feature/a", "feature/b", "feature/c"]);
    expect(st.buf.text).toBe("feature/a");
    st = reduce(st, { type: "key", key: "tab" }).state;
    expect(st.buf.text).toBe("feature/b");
    st = reduce(st, { type: "key", key: "S-tab" }).state;
    st = reduce(st, { type: "key", key: "S-tab" }).state;
    expect(st.buf.text).toBe("feature/c");
    st = reduce(st, { type: "key", key: "tab" }).state;
    expect(st.buf.text).toBe("feature/a");
  });

  test("a completion that changes the text asks for validation", () => {
    let st = initState(spec);
    st = reduce(st, { type: "key", key: "tab" }).state;
    const r = patch(st, "completions", { base: "feature/", items: ["feature/a"] });
    expect(r.effects).toEqual([{ type: "event", event: { action: "change", value: "feature/a" } }]);
  });

  test("typing drops the candidates; an answer about older text is ignored", () => {
    const st = complete(["feature/a", "feature/b"]);
    const typed = run(["z"], st).state;
    expect(typed.comp).toBeNull();
    const asked = reduce(typed, { type: "key", key: "tab" }).state;
    expect(patch(asked, "completions", { base: "feature/", items: ["feature/a"] }).state.buf.text).toBe("feature/az");
  });

  test("no candidates leaves the text alone", () => {
    const st = complete([]);
    expect(st.buf.text).toBe("feature/");
    expect(reduce(st, { type: "key", key: "tab" }).effects).toEqual([]);
  });

  test("the legend lists tab only when the spec completes", () => {
    expect(legendOf(spec).map((i) => i.key)).toEqual(["enter", "tab/S-tab", "esc"]);
    expect(legendOf({ ...spec, has_complete: false }).map((i) => i.key)).toEqual(["enter", "esc"]);
    expect(legendOf(spec).at(-1)?.priority).toBe(0);
  });
});

describe("history", () => {
  const withHist: InputSpec = { ...spec, history: ["newest", "middle", "oldest"], has_validate: false };
  const start = (text = "typed") => ({ ...initState(withHist), buf: bufOf(text) });

  test("up walks back and stops at the oldest; down walks forward and ends on what was typed", () => {
    const up = run(["up"], start());
    expect(up.state.buf.text).toBe("newest");
    expect(run(["up", "up", "up", "up", "up"], start()).state.buf.text).toBe("oldest");
    expect(run(["up", "up", "down"], start()).state.buf.text).toBe("newest");
    const back = run(["up", "up", "down", "down"], start());
    expect(back.state.buf.text).toBe("typed");
    expect(back.state.hist).toBeNull();
    expect(run(["down"], start()).state.buf.text).toBe("typed");
  });

  test("typing leaves the walk: the next up starts from the newest again", () => {
    const r = run(["up", "up", "x", "up"], start());
    expect(r.state.buf.text).toBe("newest");
  });

  test("a walked entry is validated, submitted as shown, and the legend names the keys", () => {
    const v = { ...start(), spec: { ...withHist, has_validate: true } };
    const r = run(["up"], v);
    expect(r.effects.map((e) => e.event?.action)).toEqual(["change"]);
    const s = run(["up", "return"], start());
    expect(s.effects.at(-1)?.event).toEqual({ action: "submit", value: "newest" });
    expect(legendOf(withHist).map((i) => i.key)).toContain("up/down");
    expect(legendOf(spec).map((i) => i.key)).not.toContain("up/down");
  });

  test("a secret has no history", () => {
    const sec = { ...start(), spec: { ...withHist, secret: true } };
    expect(run(["up"], sec).state.buf.text).toBe("typed");
  });
});
