// One-line text editing as a pure function, shared by Input and Form. Positions count characters
// (code points), not bytes, so `é` and emoji move as one.
export interface Buf {
  text: string;
  /** Caret position: 0 is before the first character. */
  pos: number;
}

export const chars = (s: string): string[] => [...s];
export const bufOf = (text: string): Buf => ({ text, pos: chars(text).length });

/** Apply a key (as keys.ts names it) to the buffer; null when the key is not an editing key. */
export function editKey(b: Buf, key: string): Buf | null {
  const cs = chars(b.text);
  const at = Math.max(0, Math.min(b.pos, cs.length));
  const make = (next: string[], pos: number): Buf => ({ text: next.join(""), pos });
  switch (key) {
    case "left":
    case "C-b":
      return { ...b, pos: Math.max(0, at - 1) };
    case "right":
    case "C-f":
      return { ...b, pos: Math.min(cs.length, at + 1) };
    case "home":
    case "C-a":
      return { ...b, pos: 0 };
    case "end":
    case "C-e":
      return { ...b, pos: cs.length };
    case "backspace":
    case "C-h":
      return at === 0 ? { ...b, pos: at } : make([...cs.slice(0, at - 1), ...cs.slice(at)], at - 1);
    case "delete":
      return make([...cs.slice(0, at), ...cs.slice(at + 1)], at);
    case "C-u":
      return make(cs.slice(at), 0);
    case "C-w": {
      let i = at;
      while (i > 0 && cs[i - 1] === " ") i--;
      while (i > 0 && cs[i - 1] !== " ") i--;
      return make([...cs.slice(0, i), ...cs.slice(at)], i);
    }
    case "space":
      return make([...cs.slice(0, at), " ", ...cs.slice(at)], at + 1);
    default:
      if (chars(key).length === 1 && key >= " ") return make([...cs.slice(0, at), key, ...cs.slice(at)], at + 1);
      return null;
  }
}

/**
 * The part of `text` to show in `room` cells with the caret inside it: [before, caret, after].
 * The caret cell is the character under it, or a space at the end. Scrolls by character.
 */
export function window(b: Buf, room: number, display: (c: string) => string = (c) => c): [string, string, string] {
  const cs = chars(b.text).map(display);
  const at = Math.max(0, Math.min(b.pos, cs.length));
  const start = Math.max(0, at - (room - 1));
  const end = Math.min(cs.length, start + Math.max(1, room));
  const caret = cs[at] ?? " ";
  const after = cs.slice(at + 1, end);
  return [cs.slice(start, at).join(""), caret, after.join("")];
}
