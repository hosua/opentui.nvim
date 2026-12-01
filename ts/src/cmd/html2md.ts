// html -> markdown through mdream. Also the fetch+cache half of `md view --url`.
import { createHash } from "node:crypto";
import { existsSync, mkdirSync, readFileSync, writeFileSync } from "node:fs";
import { join } from "node:path";
import type { MdreamOptions } from "mdream";
import { htmlToMarkdown } from "../mdream.ts";

export interface ConvertOptions {
  origin?: string;
  /** Keep only the elements matching these selectors (mdream filter.include). */
  select?: string[];
  /** Isolate the main content area (<main>, <article>), drop nav and footers. */
  main?: boolean;
  /** Strip tracking links, empty images and similar noise. */
  clean?: boolean;
}

export function convert(html: string, o: ConvertOptions = {}): string {
  const opts: Partial<MdreamOptions> = {};
  if (o.origin) opts.origin = o.origin;
  if (o.main) opts.isolateMain = true;
  if (o.clean) opts.clean = true;
  if (o.select && o.select.length > 0) opts.filter = { include: o.select };
  return htmlToMarkdown(html, opts);
}

export async function readStdin(): Promise<string> {
  return await new Response(Bun.stdin.stream()).text();
}

export async function fetchText(url: string): Promise<{ body: string; markdown: boolean }> {
  let res: Response;
  try {
    res = await fetch(url, { headers: { "user-agent": "opentui-nvim", accept: "text/html,text/markdown,text/plain;q=0.9,*/*;q=0.5" } });
  } catch (e) {
    throw new Error(`could not fetch ${url}: ${e instanceof Error ? e.message : String(e)}`);
  }
  if (!res.ok) throw new Error(`could not fetch ${url}: HTTP ${res.status} ${res.statusText}`);
  const body = await res.text();
  const type = res.headers.get("content-type") ?? "";
  // Markdown and plain text pass through untouched; anything else is treated as HTML.
  return { body, markdown: /markdown|text\/plain/i.test(type) || /\.(md|markdown)(\?|#|$)/i.test(url) };
}

/** Fetch `url` as markdown, through the cache dir when one is given (keyed by the URL). */
export async function urlToMarkdown(url: string, o: ConvertOptions & { cache?: string; refresh?: boolean } = {}): Promise<string> {
  let file: string | undefined;
  if (o.cache) {
    mkdirSync(o.cache, { recursive: true });
    file = join(o.cache, `${createHash("sha256").update(url).digest("hex").slice(0, 24)}.md`);
    if (!o.refresh && existsSync(file)) return readFileSync(file, "utf8");
  }
  const got = await fetchText(url);
  const md = got.markdown ? got.body : convert(got.body, { origin: url, ...o });
  if (file) writeFileSync(file, md);
  return md;
}

export const HTML2MD_HELP = `Usage: opentui-nvim html2md [--url URL | --file FILE | -] [options]

Convert HTML to markdown (mdream) and print it on stdout.

Input (one of; default is stdin):
  --url URL        fetch URL and convert it (markdown and plain text pass through)
  --file FILE      read FILE
  -                read stdin

Options:
  --select SEL     keep only elements matching SEL (repeatable; mdream filter include)
  --main           isolate the main content area (<main>, <article>)
  --clean          strip tracking parameters, empty links and images
  --origin URL     resolve relative links against URL (defaults to --url)
  -h, --help       show this help

Exit codes: 0 ok, 1 could not read or fetch the input, 2 bad usage.
`;
