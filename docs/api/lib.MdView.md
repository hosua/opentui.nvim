# lib.MdView
<!-- type: library -->
`MdView` is the markdown viewer as an app component. Inside an app it draws with the theme's tokens.

## Fields

- `content` (required): the markdown text. A new `content` starts a fresh page: no link chosen, search cleared.
- `title`, `legend` (show the in-window legend: `false` in a float), `truecolor`, `onQuit`.
- `size`: the inner size `AppWindow` gives. `header = false` hides the title bar. `themed` is on by default inside an app.
- `onLink(link, view)`: `Tab` and `S-Tab` pick a link; `⏎` calls this. Without it there are no link keys.
- `keys`: extra `{ key, desc, run(view) }`, bound and listed with the viewer's own. A plugin key wins.
- `history = { canBack, canForward, onBack, onForward }`: `H` and `L`, listed only while they can go.
- `initialScroll`, `onLegend(items)`.
- `active` (default `true`): while `false` the view binds no keys at all and its legend is empty. Use it for a view that is not the one the user is in, instead of binding keys that do nothing. Set it back to `true` and the keys and the legend return.
- `renderBlock(block, ctx)`: draw a block yourself. It is called for each top-level block and each code block, like OpenTUI's `<markdown renderBlock>`. Return a Renderable to show instead, or nothing (or `ctx.defaultRender()`) to keep the default. `ctx.syntaxStyle` is the viewer's own, so a code block you draw keeps its colours. Keep the function stable with `useCallback`: a new one redraws the page. Search and the heading api see the block either way.
- A committed search (`/`, then `⏎`) colours its matches in the `match` token, bold and underlined, inside paragraphs, headings and table cells. It follows `n`, `N` and a new search. Smart case, as the search itself: an all-lower-case query ignores case. A match that crosses a bold or a link in the middle of a word is not coloured, and code blocks are not either (the search still jumps to them).
- `viewRef`: an object (`useRef`) whose `current` is the `view` while the view is shown, so you can read headings and scroll from anywhere, not only from a key.
- `view` has `scrollTop()`, `scrollTo(row)`, `headings()`, `scrollToHeading(target)`, `links`, `link()` and `quit()`.
- `view.headings()` lists the page's top-level headings in reading order as `{ index, level, text, row }`, with the row each sits on. It is empty until the page has been drawn once. A heading inside a quote or a list is not listed.
- `view.scrollToHeading(target)` scrolls to a heading by its position in `headings()` or by its text (case does not matter). It returns `false` and does not move when there is no such heading.

## Examples

```tsx frame size=50x10
import { AppWindow } from "opentui-nvim/app";
import { MdView } from "opentui-nvim/mdview";
import { useState } from "react";

const page = "# Notes\n\nSome **bold** text and a [link](other.md).\n\n- one\n- two\n";

export default function main() {
  const [legend, setLegend] = useState([]);
  return (
    <AppWindow legend={legend}>
      {(inner) => <MdView content={page} title="notes" legend={false} truecolor header={false} size={inner} onQuit={() => {}} onLegend={setLegend} />}
    </AppWindow>
  );
}
```

```output
╭────────────────────────────────────────────────╮
│ Notes                                          │
│                                                │
│ Some bold text and a link (other.md).          │
│                                                │
│ - one                                          │
│ - two                                          │
│                                                │
│ All                                            │
╰──── j k move  gg G first, last  q/Esc quit ────╯
```

```tsx frame size=50x10 keys=tab
import { AppWindow } from "opentui-nvim/app";
import { MdView } from "opentui-nvim/mdview";
import { useState } from "react";

const page = "# Index\n\nSee [the guide](guide.md).";

export default function main() {
  const [legend, setLegend] = useState([]);
  return (
    <AppWindow legend={legend}>
      {(inner) => (
        <MdView content={page} title="index" legend={false} truecolor header={false} size={inner}
          onQuit={() => {}} onLegend={setLegend} onLink={() => {}} />
      )}
    </AppWindow>
  );
}
```

```output
╭────────────────────────────────────────────────╮
│ Index                                          │
│                                                │
│ See the guide (guide.md).                      │
│                                                │
│                                                │
│                                                │
│                                                │
│ 1/1  the guide  →  guide.md                    │
╰── j k move  ⇥/⇧⇥ link  ⏎ follow  q/Esc quit ───╯
```

```tsx frame size=50x10 keys=s
import { AppWindow } from "opentui-nvim/app";
import { MdView } from "opentui-nvim/mdview";
import { useState } from "react";

const page = "# Guide\n\nIntro.\n\n## Setup\n\nSetup text.\n\n## Usage\n\nUsage text.\n\n## Notes\n\nNotes text.\n\n- a\n- b\n- c\n- d\n";

export default function main() {
  const [legend, setLegend] = useState([]);
  return (
    <AppWindow legend={legend}>
      {(inner) => (
        <MdView content={page} title="guide" legend={false} truecolor header={false} size={inner} onQuit={() => {}} onLegend={setLegend}
          keys={[{ key: "s", desc: "usage", run: (view) => view.scrollToHeading("usage") }]} />
      )}
    </AppWindow>
  );
}
```

```output
╭────────────────────────────────────────────────╮
│ Usage                                          │
│                                                │
│ Usage text.                                    │
│                                               █│
│ Notes                                         █│
│                                                │
│ Notes text.                                    │
│ 62%                                            │
╰──────── j k move  s usage  q/Esc quit ─────────╯
```

```tsx frame size=50x10
import { TextRenderable } from "@opentui/core";
import { useRenderer } from "@opentui/react";
import { AppWindow } from "opentui-nvim/app";
import { MdView } from "opentui-nvim/mdview";
import { useCallback, useState } from "react";

const page = "# Notes\n\nBefore.\n\n```ts\nconst answer = 42;\n```\n\nAfter.\n";

export default function main() {
  const renderer = useRenderer();
  const [legend, setLegend] = useState([]);
  const renderBlock = useCallback(
    (block, ctx) => (block.kind === "code" ? new TextRenderable(renderer, { content: `[${block.lang}] ${block.text.trim()}` }) : ctx.defaultRender()),
    [renderer],
  );
  return (
    <AppWindow legend={legend}>
      {(inner) => <MdView content={page} title="notes" legend={false} truecolor header={false} size={inner} onQuit={() => {}} onLegend={setLegend} renderBlock={renderBlock} />}
    </AppWindow>
  );
}
```

```output
╭────────────────────────────────────────────────╮
│ Notes                                          │
│                                                │
│ Before.                                        │
│                                                │
│ [ts] const answer = 42;                        │
│                                                │
│ After.                                         │
│ All                                            │
╰──── j k move  gg G first, last  q/Esc quit ────╯
```

## Errors

- Without `onLink`, `Tab` does nothing and the legend has no link keys.
- A link `href` is handed to `onLink` as written; resolving it is the app's job.
- `renderBlock` that throws is an app error: the window closes with `on_close("error")`.

## Feature flag

- `ui.features.app_mdview`, `ui.features.mdview_active`, `ui.features.mdview_render_block`, `ui.features.mdview_search_highlight`, `ui.features.mdview_headings`
