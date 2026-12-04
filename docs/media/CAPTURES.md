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

## Dialogs: `:OpenTUI demo confirm|input|form` (recorded by the tester on feature/ui-confirm-input-form @ 00e4172; regenerate with `docs/tapes/capture.sh`)

All on the catppuccin palette in a clean nvim unless the name ends in `-light` (one_light). Each is a small centred float with the title in the top border and the one-line legend in the bottom border.

- `docs/media/confirm.png`: `:OpenTUI demo confirm`. Title `Discard changes` in the danger colour (red-pink). Body: two file names and `This cannot be undone.`; then two choice rows, `y discard` (danger colour) and `n keep` with the green selection bar (the safe default is selected). Legend: `y discard  n keep  j/k move  ⏎ select  esc/q cancel`. Keys: `:OpenTUI demo confirm` ⏎. README section: `ui.confirm`.
- `docs/media/confirm-danger.png`: the same after `k`: the selection bar moved onto `y discard`. Keys: `k`. README section: `ui.confirm` (danger default).
- `docs/media/confirm.gif`: open, `k` (move to discard), `j` (back), `n` (answer): the window closes and the message line reads `opentui demo: closed (select)` after `choice n`. README section: `ui.confirm`.
- `docs/media/confirm-light.png`: the same confirm on one_light: red title and `y discard`, dark grey selection bar with white text on `n keep`, blue keys in the legend.
- `docs/media/input.png`: `:OpenTUI demo input`. Title `New branch`; prompt line `Branch name (no spaces; tab completes)` in grey; the field `› feature/` with the cursor. Legend: `⏎ submit  ⇥/⇧⇥ complete  esc cancel`. Keys: `:OpenTUI demo input` ⏎. README section: `ui.input`.
- `docs/media/input-error.png`: after typing `a b`: the field reads `› feature/a b` and a red line `✗ no spaces in a branch name` appears under it (validation answered by the Lua callback). Keys: `a`, `␣`, `b`. README section: `ui.input` (validate).
- `docs/media/input-complete.png`: after clearing the field, typing `f` and `⇥`: the field reads `› feature/alpha` and the grey line `⇥ 1/3` says it is the first of three completions (another `⇥` goes to `feature/beta`, `⇧⇥` goes back). Keys: `C-u`, `f`, `⇥`. README section: `ui.input` (complete).
- `docs/media/input.gif`: open, type `a b` (error line), clear, `f` `⇥` `⇥` (cycles completions), `⏎` submits; message line `opentui demo: closed (select)`. README section: `ui.input`.
- `docs/media/input-light.png`: the input on one_light after typing `a b`: red error line on the light grey float, blue prompt marker.
- `docs/media/form.png`: `:OpenTUI demo form`. Title `Settings`; four bulleted rows with aligned values: `Name opentui`, `Autosave [x] on` (green), `Mode ‹ safe ›  how careful`, `Retries 3`. The cursor row is a green bar. Legend: `j/k move  ⏎/␣ edit  C-s submit  esc/q cancel`; it changes with the row (`toggle` on Autosave, `next  h/l cycle` on Mode). Keys: `:OpenTUI demo form` ⏎. README section: `ui.form`.
- `docs/media/form-error.png`: editing `Retries` with `99`: `[ ] off` on Autosave, `paranoid` on Mode (changed earlier), a red line `✗ at most 10` under the field; legend `⏎ keep  C-s submit  esc undo`. Keys: `j` `␣` (toggle), `j` `⏎` (cycle mode), `j` `⏎` (edit), `⌫`, `99`, `⏎`. README section: `ui.form` (number limits).
- `docs/media/form.gif`: the whole flow: toggle Autosave with `␣`, cycle Mode with `⏎`, edit Retries (99 is refused, 7 is kept), `C-s` submits; the message line shows the callbacks answering. README section: `ui.form`.
- `docs/media/form-light.png`: the form on one_light with the cursor on the Mode row: legend `j/k move  ⏎/␣ next  h/l cycle  C-s submit  esc/q cancel`, dark grey bar.
- `docs/media/dialogs-light.gif`: confirm, input (error) and form on one_light, one after another, each closed with `Esc`. README section: Themes.

Known frame quirk: vhs `Screenshot` can show the frame just before or after the step; each still was checked by eye against its description above. The `␣` glyph renders as a small `␣` in the recording font; it is correct in the legend text.
