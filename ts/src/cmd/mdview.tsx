// `md view` help text; the viewer itself is the library's MdView (lib/mdview.tsx).
export { MdView } from "../lib/mdview.tsx";

export const MD_HELP = `Usage: opentui-nvim md view [--file FILE | --url URL | -] [options]

Open a full-screen, vim-like markdown viewer. Fenced code is highlighted with tree-sitter.

Input (one of; default is stdin):
  --file FILE      a markdown file
  --url URL        fetch URL, convert HTML with mdream, show it (cached in --cache)
  -                read markdown from stdin

Options:
  --title T        title in the header bar (default: file name, URL or first heading)
  --cache DIR      cache fetched pages here, keyed by URL
  --refresh        ignore the cache entry and fetch again
  --redirects MODE with --url: same-origin (default), any or none. A redirect to another host
                   or a non-2xx status is an error ("could not fetch URL: REASON", exit 1).
  --select SEL     with --url: keep only elements matching SEL (repeatable)
  --main           with --url: isolate the main content area
  --no-legend      hide the key legend (the nvim float already shows one)
  --truecolor / --no-truecolor
                   force 24-bit colour on or off (default: saved choice, then COLORTERM)
  -h, --help       show this help

Keys: j k move, gg G first and last, ^d ^u half page, ^f ^b page, / search,
n N next and previous match, q or Esc quit. Counts work (5j, 12G). Nothing else is bound.

Exit codes: 0 ok, 1 could not read the input or start the UI, 2 bad usage.
`;
