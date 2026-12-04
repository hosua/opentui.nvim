// A small, cheap syntax colouring for preview panes: comments, strings, numbers and keywords for
// the languages people preview most. Not a parser: a line scanner with one bit of state (inside a
// block comment). Anything it does not know is drawn plain. Colours are theme tokens, so a light
// theme or a muted one needs nothing here. Pure.
import type { Seg } from "../../rows.ts";
import type { Tokens } from "../../theme.ts";

interface Lang {
  line: string[];
  block?: [string, string];
  keywords: Set<string>;
  /** Quote characters that open a string. */
  quotes: string;
}

const words = (s: string) => new Set(s.split(/\s+/).filter(Boolean));

const C_LIKE = words(
  "if else for while do switch case break continue return function fn func let const var mut pub struct enum impl trait type interface class new delete import export from package use mod static void int char bool true false null nil this self super try catch finally throw throws async await yield in of as match where extends implements public private protected namespace typename template",
);
const LANGS: Record<string, Lang> = {
  lua: {
    line: ["--"],
    block: ["--[[", "]]"],
    quotes: "\"'",
    keywords: words("and break do else elseif end false for function goto if in local nil not or repeat return then true until while"),
  },
  python: {
    line: ["#"],
    quotes: "\"'",
    keywords: words(
      "and as assert async await break class continue def del elif else except finally for from global if import in is lambda nonlocal not or pass raise return try while with yield None True False self",
    ),
  },
  sh: {
    line: ["#"],
    quotes: "\"'",
    keywords: words(
      "if then else elif fi for while until do done case esac in function local export return exit set unset readonly source echo",
    ),
  },
  clike: { line: ["//"], block: ["/*", "*/"], quotes: "\"'`", keywords: C_LIKE },
  json: { line: [], quotes: '"', keywords: words("true false null") },
  hash: { line: ["#"], quotes: "\"'", keywords: words("true false null yes no on off") },
};

const ALIASES: Record<string, string> = {
  lua: "lua",
  python: "python",
  py: "python",
  sh: "sh",
  bash: "sh",
  zsh: "sh",
  fish: "sh",
  javascript: "clike",
  typescript: "clike",
  javascriptreact: "clike",
  typescriptreact: "clike",
  js: "clike",
  ts: "clike",
  tsx: "clike",
  jsx: "clike",
  c: "clike",
  cpp: "clike",
  rust: "clike",
  go: "clike",
  java: "clike",
  kotlin: "clike",
  swift: "clike",
  cs: "clike",
  json: "json",
  jsonc: "clike",
  yaml: "hash",
  toml: "hash",
  make: "hash",
  conf: "hash",
  dosini: "hash",
  gitconfig: "hash",
};

export const supported = (lang: string | undefined): boolean => lang !== undefined && ALIASES[lang.toLowerCase()] !== undefined;

type Cls = "comment" | "string" | "number" | "keyword" | "plain";

function colour(cls: Cls, k: Tokens): Pick<Seg, "fg" | "italic"> {
  switch (cls) {
    case "comment":
      return { fg: k.desc, italic: true };
    case "string":
      return { fg: k.ok };
    case "number":
      return { fg: k.warn };
    case "keyword":
      return { fg: k.mode };
    default:
      return { fg: k.fg };
  }
}

/** The segments of each line, coloured; `null` when the language is unknown (draw plain). */
export function highlight(lines: readonly string[], lang: string | undefined, k: Tokens): Seg[][] | null {
  const def = lang ? LANGS[ALIASES[lang.toLowerCase()] ?? ""] : undefined;
  if (!def) return null;
  let inBlock = false;
  return lines.map((line) => {
    const out: { t: string; cls: Cls }[] = [];
    const push = (t: string, cls: Cls) => {
      const last = out[out.length - 1];
      if (last && last.cls === cls) last.t += t;
      else out.push({ t, cls });
    };
    let i = 0;
    while (i < line.length) {
      if (inBlock && def.block) {
        const end = line.indexOf(def.block[1], i);
        const stop = end < 0 ? line.length : end + def.block[1].length;
        push(line.slice(i, stop), "comment");
        i = stop;
        inBlock = end < 0;
        continue;
      }
      const rest = line.slice(i);
      if (def.block && rest.startsWith(def.block[0])) {
        inBlock = true;
        // the opener is consumed here; the loop above finds the closer
        push(def.block[0], "comment");
        i += def.block[0].length;
        continue;
      }
      if (def.line.some((p) => rest.startsWith(p))) {
        push(rest, "comment");
        break;
      }
      const ch = line[i] as string;
      if (def.quotes.includes(ch)) {
        let j = i + 1;
        while (j < line.length && line[j] !== ch) j += line[j] === "\\" ? 2 : 1;
        push(line.slice(i, Math.min(j + 1, line.length)), "string");
        i = Math.min(j + 1, line.length);
        continue;
      }
      const num = /^\d[\d_.]*(?:[xX][0-9a-fA-F]+)?/.exec(rest);
      if (num && !/[A-Za-z_]/.test(line[i - 1] ?? " ")) {
        push(num[0], "number");
        i += num[0].length;
        continue;
      }
      const word = /^[A-Za-z_][A-Za-z0-9_]*/.exec(rest);
      if (word) {
        push(word[0], def.keywords.has(word[0]) ? "keyword" : "plain");
        i += word[0].length;
        continue;
      }
      push(ch, "plain");
      i += 1;
    }
    return out.map((s) => ({ t: s.t, ...colour(s.cls, k) }));
  });
}
