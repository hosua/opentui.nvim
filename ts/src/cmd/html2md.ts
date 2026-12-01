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

/** How far a fetch may follow redirects: never, within the same host, or anywhere. */
export type Redirects = "none" | "same-origin" | "any";

export const REDIRECT_MODES: readonly Redirects[] = ["none", "same-origin", "any"];
const MAX_HOPS = 10;

/** A fetch that did not end in a 2xx page. The message is one line, ready to print. */
export class FetchError extends Error {
  constructor(url: string, reason: string) {
    super(`could not fetch ${url}: ${reason}`);
  }
}

const oneLine = (e: unknown) => (e instanceof Error ? e.message : String(e)).split("\n")[0] as string;

/**
 * GET `url`. Redirects are followed by hand so a page that moved elsewhere cannot pass for
 * the page that was asked for: by default only redirects that stay on the same host (http to
 * https, a trailing slash) are followed; `redirects: "any"` follows everything, "none" nothing.
 * Any final status outside 2xx is an error.
 */
export async function fetchText(url: string, redirects: Redirects = "same-origin"): Promise<{ body: string; markdown: boolean }> {
  let current: URL;
  try {
    current = new URL(url);
  } catch {
    throw new FetchError(url, "not a valid URL");
  }
  const host = current.hostname;
  for (let hop = 0; ; hop++) {
    let res: Response;
    try {
      res = await fetch(current, {
        redirect: "manual",
        headers: { "user-agent": "opentui-nvim", accept: "text/html,text/markdown,text/plain;q=0.9,*/*;q=0.5" },
      });
    } catch (e) {
      throw new FetchError(url, oneLine(e));
    }
    if (res.status >= 300 && res.status < 400 && res.headers.has("location")) {
      let next: URL;
      try {
        next = new URL(res.headers.get("location") as string, current);
      } catch {
        throw new FetchError(url, `redirect (${res.status}) to an invalid location`);
      }
      if (redirects === "none") throw new FetchError(url, `redirected (${res.status}) to ${next} and redirects are off (--redirects=none)`);
      if (redirects === "same-origin" && next.hostname !== host) {
        throw new FetchError(url, `redirected (${res.status}) to ${next}, another host (use --redirects=any to follow it)`);
      }
      if (hop >= MAX_HOPS) throw new FetchError(url, `more than ${MAX_HOPS} redirects`);
      current = next;
      continue;
    }
    if (!res.ok) throw new FetchError(url, `HTTP ${res.status} ${res.statusText}`.trim());
    const body = await res.text();
    const type = res.headers.get("content-type") ?? "";
    // Markdown and plain text pass through untouched; anything else is treated as HTML.
    return { body, markdown: /markdown|text\/plain/i.test(type) || /\.(md|markdown)(\?|#|$)/i.test(current.pathname) };
  }
}

/** Fetch `url` as markdown, through the cache dir when one is given (keyed by the URL). */
export async function urlToMarkdown(
  url: string,
  o: ConvertOptions & { cache?: string; refresh?: boolean; redirects?: Redirects } = {},
): Promise<string> {
  let file: string | undefined;
  if (o.cache) {
    mkdirSync(o.cache, { recursive: true });
    file = join(o.cache, `${createHash("sha256").update(url).digest("hex").slice(0, 24)}.md`);
    if (!o.refresh && existsSync(file)) return readFileSync(file, "utf8");
  }
  const got = await fetchText(url, o.redirects);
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
  --redirects MODE which redirects --url may follow: same-origin (default: same host only,
                   e.g. http to https), any, or none. Anything else, and any non-2xx
                   status, is an error: "opentui-nvim: could not fetch URL: REASON", exit 1.
  --origin URL     resolve relative links against URL (defaults to --url)
  -h, --help       show this help

Exit codes: 0 ok, 1 could not read or fetch the input (including a missing page or a
redirect to another host), 2 bad usage.
`;
