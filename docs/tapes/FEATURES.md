# Tape features

- `md`: `:OpenTUI md doc.md` in a float, with the footer legend (`docs/tapes/md.tape`, `docs/media/md.*`).
- `md-view`: the standalone markdown viewer (`docs/tapes/md-view.tape`, `docs/media/md-view.*`).
- `demo`: `:OpenTUI demo`, a window declared from Lua (`ui.list`), catppuccin palette (`docs/tapes/demo.tape`, `docs/media/demo.gif`, `demo.png`, `demo-callbacks.png`).
- `demo-light`: the same window on the one_light palette (`docs/tapes/demo-light.tape`, `docs/media/demo-light.gif`, `demo-light.png`, `demo-light-callbacks.png`).
- `demo popup` / `theme dump`: text captures only (`docs/tapes/captures/*.txt`), no frames: the fallback is plain popup.nvim and the dump is JSON.
- `orphans`: not a README feature; `tests/live/orphans.sh` counts leftover processes per Neovim.
- `confirm`, `input`, `form`: `:OpenTUI demo confirm|input|form` (`docs/tapes/{confirm,input,form}.tape`, `docs/media/{confirm,input,form}*.png|gif`), catppuccin; `dialogs-light` the same three on one_light (`docs/tapes/dialogs-light.tape`).
- `dialogs popup`: the popup.nvim fallbacks (`:OpenTUI demo confirm|input|form popup`): not recorded; plain popup.nvim and `vim.ui.input` prompts.
- `table`: `:OpenTUI demo table` (`docs/tapes/table.tape`, `docs/media/table*.png|gif`): sort with `s` and the header arrow, marks, search, a danger key.
- `tree`: `:OpenTUI demo tree` (`docs/tapes/tree.tape`, `docs/media/tree*.png|gif`): lazy children with the `Loading…` row.
- `preview`: `:OpenTUI demo preview` (`docs/tapes/preview.tape`, `docs/media/preview*.png|gif`): file, diff, lines and error previews, `p` toggle.
- `tabs`: `:OpenTUI demo tabs` (`docs/tapes/tabs.tape`, `docs/media/tabs*.png|gif`): list, table and tree tabs, the busy line, a bottom preview pane.
- `panes-light`: preview, tabs and table on one_light (`docs/tapes/panes-light.tape`, `docs/media/panes-light.gif`, `*-light.png`).
- Not recorded: the narrow window that drops the pane, `C-f`/`C-b` scrolling, the `/` search in a table or tab; covered by `tests/live/ui_panes_keys.sh` and the frame snapshots.
- `app`: `:OpenTUI demo app` (`docs/tapes/app.tape`, `docs/media/app*.png|gif`): a `ui.app` with a Lua handler round trip (`c`), a refused handler (`x`), retitle (`t`), resize (`r`), log (`l`) and `:OpenTUI log`; `app-light` the same on one_light (`docs/tapes/app-light.tape`). The state dir is `/tmp/opentui-demo/state` so the log holds only this run.
- Not recorded for `app`: the `focus` message (a dialog on top; `tests/live/ui_app.sh`), a handler that throws or a crashed app (`tests/live/ui_app_adversarial.sh`), `ui.confirm.sync` from a mapping (`tests/live/confirm_sync_owner.sh`).
