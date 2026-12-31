# lib.MdReader
<!-- type: library -->
`MdReader` is a markdown page to read, as an app component: a cursor moves over the drawn text with vim's motions, `/` searches inside the page, `Tab` goes from link to link. Nothing can be edited.

## Fields

- `content` (required): the markdown text. New `content` under the same `id` is an edit: the cursor stays where it was under its heading.
- `id` (required): names the document. Another `id` is another page, which opens at `start`.
- `size`: the inner size `AppWindow` gives. `active = false` binds no keys.
- `start`: where to open. `{ place }` is a place the reader reported, `{ heading: n }` the n-th heading (from 0, `-1` for the top), `{ anchor: "its-name" }` a heading by name.
- `onMove(place)`: the cursor or the view moved. Keep `place` to come back to it; it is plain data and survives a resize.
- `onLink({ text, href })`: `⏎` on a link that leaves the page. A link to a heading (`#its-name`) or an HTML `id` is followed by the reader itself, and `C-o` comes back.
- `onBack()`: `C-o` when there is no jump left to undo, for an app that opens linked pages.
- `keys`: the app's own `{ key, desc, run }`, listed first. They win over the reader's, except while a search is typed.
- `onQuit()` (required), `onLegend(items)`: the legend lists the keys that do something at the moment, except the Vim motions, which are assumed.
- `linkTargets = false`: a link shows its label only (`the setup`, not `the setup (#setup)`); the status row still says where the link under the cursor goes. A link without a label keeps its target. Set it once: it is read when the page is laid out.
- `viewRef`: its `current` has `place()`, `toAnchor(name)`, `toHeading(n)` and `note(text)` (a line in the status row until the next key).

Keys:

- Moves: `h j k l`, `w b e`, `0 ^ $`, `gg G`, `Home End`, `C-d C-u`, `PgUp PgDn`, `C-f C-b`, `C-e C-y`, with counts.
- `/` opens a prompt at the bottom left. Every key jumps to the closest match and counts anew. `⏎` locks the search, `Esc` cancels it and goes back.
- `n` and `N`: the next and previous match. The search is the reader's own; Neovim's search register is not touched.
- `Tab` and `S-Tab`: the closest link, then the next and previous. With a search locked they go to matches. `Esc` ends the search.
- `⏎` follows the link under the cursor.

A long page is laid out and searched in slices of a few milliseconds, so typing never waits. The status row shows a spinner and what was found so far.

## Examples

```tsx frame size=60x10 keys=tab
import { AppWindow } from "opentui-nvim/app";
import { MdReader } from "opentui-nvim/mdreader";
import { useState } from "react";

const page = "# Notes\n\nSee [the setup](#setup) or [more](other.md).\n\n## Setup\n\nText.\n";

export default function main() {
  const [legend, setLegend] = useState([]);
  return (
    <AppWindow legend={legend}>
      {(inner) => <MdReader content={page} id="notes" size={inner} onQuit={() => {}} onLegend={setLegend} />}
    </AppWindow>
  );
}
```

```output
╭──────────────────────────────────────────────────────────╮
│ Notes                                                    │
│                                                          │
│ See the setup (#setup) or more (other.md).               │
│                                                          │
│ Setup                                                    │
│                                                          │
│ Text.                                                    │
│ 1/2  → #setup                                        All │
╰──────── / search  Tab/Shift+Tab link  q/Esc quit ────────╯
```

```tsx frame size=60x10 keys=/,m,o
import { AppWindow } from "opentui-nvim/app";
import { MdReader } from "opentui-nvim/mdreader";
import { useState } from "react";

const page = "# Notes\n\nOnce more, with more text.\n\nNo more.\n";

export default function main() {
  const [legend, setLegend] = useState([]);
  return (
    <AppWindow legend={legend}>
      {(inner) => <MdReader content={page} id="notes" size={inner} onQuit={() => {}} onLegend={setLegend} />}
    </AppWindow>
  );
}
```

```output
╭──────────────────────────────────────────────────────────╮
│ Notes                                                    │
│                                                          │
│ Once more, with more text.                               │
│                                                          │
│ No more.                                                 │
│                                                          │
│                                                          │
│ /mo█  1/3                                            All │
╰──────────── type search  ⏎ lock  esc cancel ─────────────╯
```

## Errors

- A link to a heading that is not on the page says so in the status row and does not move.
- An `href` that leaves the page is handed to `onLink` as written; resolving it is the app's job.

## Feature flag

- `ui.features.app_mdreader`, `ui.features.mdreader_link_targets`
