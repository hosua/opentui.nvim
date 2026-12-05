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

Wave B (tabs, table, tree, preview, busy line). Tapes in `docs/tapes/{table,tree,preview,tabs,panes-light}.tape`, run through a link under `/tmp/opentui-demo/` so the plugin path in the frames is not a home path. Each still was opened and checked by eye against its text.

- `docs/media/table.png`: `:OpenTUI demo table`. Title `Processes`; a header row `pid  session  memory ▾  uptime` (`▾` after memory: sorted by memory, biggest first); five process rows, right-aligned pid and memory; the top row (1.9 GB) in red, the 96 MB row in yellow (meaning colours), the cursor on the first row as a green bar. Legend: `j/k move  ⏎ select  ␣ mark  / search  s sort  gg/G ends  <C-d>/<C-u> half page  x kill  q close`. Keys: `:OpenTUI demo table` ⏎. README section: `ui.table`.
- `docs/media/table-sorted.png`: two rows marked with `●` (`␣` on `default` and `tui-apps`), the sort moved by four `s` presses to `pid ▴` (smallest first, the header word is bold and in the key colour), the cursor on `tui-apps`. Keys: `j`, `␣`, `j`, `␣`, `s` `s` `s` `s`. README section: `ui.table` (sort and marks). The `s` key cycles each column ascending then descending, then back to the plugin's order.
- `docs/media/table.gif`: the same flow plus `x` (the danger key; the message line shows `opentui demo: kill p...`) and `q` closing. README section: `ui.table`.
- `docs/media/table-light.png`: the table on one_light after `s` four times: `pid ▴` in the header, dark grey cursor bar, brown yellow row for the warn process. README section: Themes.
- `docs/media/tree.png`: `:OpenTUI demo tree`. Title `opentui.nvim` (the plugin's own directory); folders with `▸` in the info colour, files below them; the cursor on `bin` as a green bar. Legend: `j/k move  ⏎ open  / search  J/K top level  l/h open/close  ⇥/za fold  zR/zM all  gg/G ends  <C-d>/<C-u> half page  q close`. README section: `ui.tree`.
- `docs/media/tree-loading.png`: after `jjj` `l` on `lua`: `lua` shows `▾` and a grey `Loading…` row under it, because the demo answers the lazy `on_expand` 0.4 s later. Keys: `j` `j` `j` `l`. README section: `ui.tree` (lazy children).
- `docs/media/tree-opened.png`: two seconds later: the `Loading…` row is replaced by the folder `opentui` (`▸`). README section: `ui.tree` (lazy children).
- `docs/media/tree.gif`: open, load `lua`, open its child, close it with `h`, `q`. README section: `ui.tree`.
- `docs/media/preview.png`: `:OpenTUI demo preview`. Title `Preview`; a list of five files on the left (`ui.lua`, `README.md`, `pending changes`, `notes`, `gone.lua`) and a pane on the right behind a `│` divider with the header `ui.lua` and the first lines of that file in syntax colours. Legend ends `p preview  q close`. README section: `ui.preview`.
- `docs/media/preview-diff.png`: cursor on `pending changes`: the pane shows a diff, file headers (`diff --git`, `---`, `+++`) bold blue, the hunk line `@@ -12,7 +12,9 @@` in the info colour, a context line in plain text, `-local old = true` in red. The pane is only seven rows high (the window is as tall as the list), so the added lines are below the fold; `C-f` scrolls them in. Keys: `j` `j`. README section: `ui.preview` (diffs).
- `docs/media/preview-error.png`: cursor on `gone.lua`, a file that does not exist: the pane header `gone.lua` and the line `cannot read /tmp/opentui-demo/opentui.nvim/gone.lua`. Keys: `j` x4. README section: `ui.preview` (errors).
- `docs/media/preview.gif`: the files in turn (lua file, text file, diff, plain lines, missing file), then `p` hides the pane and `p` shows it again, `q` closes. README section: `ui.preview`.
- `docs/media/preview-light.png`: the diff preview on one_light: dark grey cursor bar, blue file headers, red removed line. README section: Themes.
- `docs/media/tabs.png`: `:OpenTUI demo tabs`. Title `Session manager`; a tab strip `1 Sessions  2 Processes  3 Cleanup` with `Sessions` bold, underlined and in the key colour; a rule under it; two sections side by side (`This project (2)`, `All projects (1)`); the cursor on the first header. Legend: `j/k move  J/K header  ⏎ select  / search  l/h open/close  ⇥/za fold  zR/zM all  gg/G ends  1-3 tab  [/] prev/next tab  q close`. README section: `ui.tabs`.
- `docs/media/tabs-busy.png`: tab 2 (`Processes`, now the underlined one), the table inside it, and under the rows a grey line `Refreshing processes…` just above the bottom border: `r` was pressed and the callback called `h:busy`. The legend is the table's plus `r refresh  1-3 tab  [/] prev/next tab`. Keys: `2`, `j` `j`, `r`. README section: `ui.tabs` and handle `busy`/`idle`.
- `docs/media/tabs-cleanup.png`: tab 3 (`Cleanup`): a tree on top, a rule titled `/tmp/opentui-demo/opentui.nvim/doc` and below it the preview pane (the path, a blank line and `a directory`). Legend has `p preview` and the tab keys. Keys: `3`, `j`. README section: `ui.tabs` (a tab with a preview pane below).
- `docs/media/tabs.gif`: tab 1, tab 2 with the busy line, tab 3, back through 1 and 2 (each tab keeps its cursor), `q` closes. README section: `ui.tabs`.
- `docs/media/tabs-light.png`: the Processes tab on one_light with the busy line. README section: Themes.
- `docs/media/panes-light.gif`: preview (diff), tabs (busy) and table (sorted) on one_light, one after another, each closed with `q`. README section: Themes.

## Apps: `:OpenTUI demo app` (recorded by the tester on feature/ui-app-rpc @ 5ddf876; tapes `docs/tapes/app.tape`, `docs/tapes/app-light.tape`)

- `docs/media/app.png`: the demo app on catppuccin, centred float titled `Hello app`: bold line `Hello from Lua`, then grey rows `args: {"greeting":"Hello from Lua"}`, `reply: (none yet)`, `error: none`, `heard: nothing yet`, `focused: yes`. Legend in the bottom border: `c call greet  x call unknown  t retitle  r resize  l log  q close`. Keys: none (just opened with `:OpenTUI demo app`). README section: `ui.app`.
- `docs/media/app-call.png`: after `c`: `reply:` shows `{"n":1,"hello":"from Lua"}` in green and `heard:` shows `{"n":1}`, the ping Lua emitted back after answering; the message line under the window says `opentui demo: greet #1 from app`. Keys: `c`. README section: `ui.app` (handlers and `h:emit`).
- `docs/media/app-error.png`: after `x`: the `error:` line is red, `unknown handler "nope" (this window declares: greet)`: a call to a handler Lua never declared came back as a rejected promise. Keys: `c`, `x`. README section: `ui.app` (errors).
- `docs/media/app-resized.png`: after `t` and `r`: the title reads `Hello app (1)` (the app retitled the float) and the float is smaller and centred (72 columns by 16 rows, asked for by the app, granted by Lua). Keys: `c`, `x`, `t`, `r`. README section: `ui.app` (`setTitle`, `resize`).
- `docs/media/app-log.png`: `:OpenTUI log` after `l` and `q`: a float titled `opentui log` with two lines, a `warn` for the refused handler and an `info` `hello app: 1 retitles`, each prefixed with a timestamp and `opentui.demo.app:`; legend `q/Esc close`. Keys: `c`, `x`, `t`, `r`, `l`, `q`, `:OpenTUI log`. README section: `ui.app` (the log).
- `docs/media/app.gif`: the whole sequence above on catppuccin, ending with the log float and `q`.
- `docs/media/app-light.png`, `app-light-call.png`, `app-light-error.png`, `app-light-resized.png`, `app-light-log.png`, `app-light.gif`: the same frames on one_light (white background, dark text, blue title and keys, red error line). README section: Themes. (`app-light-log.png` was cut from the end of the gif: vhs's Screenshot caught the screen before the float drew.)

## Wave E

- `wave-e-page.png` (Apps): Tab then Enter followed North. The page reads `Destination north.md`; its footer has `H back`, the app's `i index`, and no `L forward`.
- `wave-e-app-tree.png` (Apps): `l` unfolded `Copper root`, revealing the indented `Copper leaf`.
- `wave-e-app-list.png` (Apps): the embedded SectionList opens on `Copper section (1)`, with the leaf below the header.
- `wave-e-filter.png` (Lists): after `/green`, only `Mint green` and `Teal green` remain. The prompt shows `2 of 3` and Enter to keep; the inventory header itself has no count.
- `wave-e-confirm.png` (Danger keys): after clearing the filter, Space, `j`, Space, `D` opens `Remove`. It names both marked pigments and defaults to `n keep`.
- `wave-e-markdown.png` (Tables and previews): the intro precedes the Name and Finish columns. Copper is expanded; its pane displays a heading and the text `Mineral pigment`.
- `wave-e-styled.png` (Tables and previews): `j` then `S` reverses the families, keeping Verdigris under Copper. Its preview reads `Patina on copper` in two styles.
- `wave-e-added-tab.png` (Tabs): the initially single-tab atlas now shows `1 Catalog  2 Detail` and `New sample` in the selected Detail tab.
