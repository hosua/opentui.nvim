# README captures

Regenerate all with `docs/tapes/capture.sh` (needs vhs, ttyd, ffmpeg, `bin/opentui-nvim`, popup.nvim with `legend.footer`).

- `docs/media/md.png`: `:OpenTUI md doc.md` in a clean nvim. A centered float titled `doc.md` holds the markdown viewer (header bar with `0%`, highlighted TypeScript code, list, headings, scrollbar). The bottom border carries the one-line legend `j/k move  gg/G ends  C-d/C-u half  C-f/C-b page  1-9 count  / search  n/N next  q/Esc quit`. Keys: `:OpenTUI md doc.md` ⏎. README section: Usage → `:OpenTUI md`.
- `docs/media/md.gif`: the same float driven end to end: open, `jjjj`, `G` (100%), `gg`, `/Section 3` ⏎ (jumps to it), `q` closes the float. README section: Usage → `:OpenTUI md`.
- `docs/media/md-search.png`: the float after `/Section 3` ⏎: the document scrolled to Section 3 (22%), the search prompt `/Section 3` on the bottom row. Keys: `/Section 3` ⏎. README section: Usage → `:OpenTUI md` (search).
- `docs/media/md-view.png`: `opentui-nvim md view --file doc.md` in a plain terminal: full-screen viewer, title bar, `0%`, syntax-highlighted code, the viewer's own legend in the last two rows (`j k move`, `gg G first, last`, `^d ^u half page`, `^f ^b page`, `1-9 count`, `/ n N search`, `q esc quit`, on two rows). README section: Usage → `md view`.
- `docs/media/md-view.gif`: the source gif for `md-view.png`.

Not captured: `md view --url` (needs the network; see the text check in the test report), `:checkhealth opentui`.
