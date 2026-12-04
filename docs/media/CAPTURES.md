# README captures

Regenerate all with `docs/tapes/capture.sh` (needs vhs, ttyd, ffmpeg, `bin/opentui-nvim`, popup.nvim with `legend.footer`).

- `docs/media/md.png`: `:OpenTUI md doc.md` in a clean nvim. A centered float titled `doc.md` holds the markdown viewer (header bar with `0%`, highlighted TypeScript code, list, headings, scrollbar). The bottom border carries the one-line legend `j/k move  gg/G ends  C-d/C-u half  C-f/C-b page  1-9 count  / search  n/N next  q/Esc quit`. Keys: `:OpenTUI md doc.md` ⏎. README section: Usage → `:OpenTUI md`.
- `docs/media/md.gif`: the same float driven end to end: open, `jjjj`, `G` (100%), `gg`, `/Section 3` ⏎ (jumps to it), `q` closes the float. README section: Usage → `:OpenTUI md`.
- `docs/media/md-search.png`: the float after `/Section 3` ⏎: the document scrolled to Section 3 (22%), the search prompt `/Section 3` on the bottom row. Keys: `/Section 3` ⏎. README section: Usage → `:OpenTUI md` (search).
- `docs/media/md-view.png`: `opentui-nvim md view --file doc.md` in a plain terminal: full-screen viewer, title bar, `0%`, syntax-highlighted code, the viewer's own legend in the last two rows (`j k move`, `gg G first, last`, `^d ^u half page`, `^f ^b page`, `1-9 count`, `/ n N search`, `q esc quit`, on two rows). README section: Usage → `md view`.
- `docs/media/md-view.gif`: the source gif for `md-view.png`.

Not captured: `md view --url` (needs the network; see the text check in the test report), `:checkhealth opentui`.

## UI core prototype: `:OpenTUI demo` (recorded by the tester on feature/ui-core-prototype @ ca613b6, after the contrast fixes; regenerate with `docs/tapes/capture.sh`)

- `docs/media/demo.png`: `:OpenTUI demo` on the catppuccin palette in a clean nvim. A centred float titled `OpenTUI demo` in the top border. Inside, an intro section `How to read this window` (three grey lines), then two columns: left `Targets (3)` (working tree / origin/main / another branch…, grey hints) and `Keymaps (3)` (mode, `<leader>` lhs, label, grey plugin hint); right `Meaning colours (4)` (danger red, warning yellow, success green, notice cyan rows) and `Archived (collapsed) (2)` shown folded with `▸`. The bottom border carries the legend `j/k move  J/K header  ⏎ select  ␣ mark  / search  l/h open/close  ⇥/za fold  zR/zM all  gg/G ends  t tag  D discard  q close` (bright keys, grey descriptions). The cursor row (the `Targets` header) is a green bar with dark text. Keys: `:OpenTUI demo` ⏎. README section: Declaring a window from Lua.
- `docs/media/demo-callbacks.png`: the same window after marking two rows and pressing `t`: `●` marks beside `origin/main` and `another branch…`, the green cursor bar on the last one, and the message line `opentui demo: action "tag" on branch; marked: trunk, branch` (the Lua callback answering through vim.notify). Cut from the gif at 5.8 s. Keys: `jjj`, `␣`, `j`, `␣`, `t`. README section: Declaring a window from Lua (callbacks).
- `docs/media/demo.gif`: the catppuccin flow: open, move down, mark two rows with `␣`, `t` (action reaches Lua), `/Keym` ⏎ (jump search), `za` (fold), `q` closes. README section: Declaring a window from Lua.
- `docs/media/demo-light.png`: the same opening screen on the one_light palette: light grey float, blue section headings, mode letters in purple, the cursor bar dark grey. README section: Declaring a window from Lua (themes).
- `docs/media/demo-light-callbacks.png`: one_light after marking and `t`: green `●` marks, dark grey cursor bar with white text on `another branch…`, message line `opentui demo: action "tag" on branch; marked: trunk, branch`. Cut from the gif at 5.8 s. README section: Declaring a window from Lua (themes).
- `docs/media/demo-light.gif`: the one_light flow, same keys as `demo.gif`.

Text captures (no vhs frame needed, `docs/tapes/captures/`):

- `docs/tapes/captures/demo-popup.txt`: `:OpenTUI demo popup`, the popup.list_menu fallback: the same rows as plain bullets, no folding or columns, legend `j/k/↑/↓ move  gg/G first/last  Enter select  t tag  D discard  q/<Esc> dismiss` (popup.nvim's own wording, not the OpenTUI icons). README section: Fallback.
- `docs/tapes/captures/demo-popup-select.txt`: after `j j ⏎` in the fallback: the popup closes and the message line reads `opentui demo: selected another branch… (branch); none marked`.
- `docs/tapes/captures/theme-dump.txt`: `:OpenTUI theme dump`: one JSON object (`tokens` with bg, fg, key, desc, select_bg, select_fg, danger, warn, ok, info, ..., `min_contrast` 4.5, `transparent`, `truecolor`). README section: Theme.
