# Tape features

- `md`: `:OpenTUI md doc.md` in a float, with the footer legend (`docs/tapes/md.tape`, `docs/media/md.*`).
- `md-view`: the standalone markdown viewer (`docs/tapes/md-view.tape`, `docs/media/md-view.*`).
- `demo`: `:OpenTUI demo`, a window declared from Lua (`ui.list`), catppuccin palette (`docs/tapes/demo.tape`, `docs/media/demo.gif`, `demo.png`, `demo-callbacks.png`).
- `demo-light`: the same window on the one_light palette (`docs/tapes/demo-light.tape`, `docs/media/demo-light.gif`, `demo-light.png`, `demo-light-callbacks.png`).
- `demo popup` / `theme dump`: text captures only (`docs/tapes/captures/*.txt`), no frames: the fallback is plain popup.nvim and the dump is JSON.
- `orphans`: not a README feature; `tests/live/orphans.sh` counts leftover processes per Neovim.
