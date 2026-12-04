#!/usr/bin/env bash
# Regenerate docs/media from docs/tapes/*.tape. Needs vhs, ttyd, ffmpeg and bin/opentui-nvim.
set -euo pipefail
cd "$(dirname "$0")/../.."
export OPENTUI_ROOT=$PWD
export POPUP_DIR=${POPUP_DIR:-$HOME/dev/hosua/nvim/submodules/popup.nvim}  # needs legend.footer (popup.nvim >= e078ff7)
d=/tmp/opentui-demo
rm -rf "$d"; mkdir -p "$d"
cp ts/test/fixtures/doc.md "$d/doc.md"
# The demos print paths of the plugin directory (the tree, the cleanup tab): run it through a link in /tmp so no home path is in a frame.
ln -s "$PWD" "$d/opentui.nvim"
export OPENTUI_ROOT=$d/opentui.nvim
for t in docs/tapes/*.tape; do vhs "$t"; done
# vhs Screenshot lags behind the screen; stills of later steps are cut from the gif.
ffmpeg -loglevel error -y -ss 6.5 -i docs/media/md.gif -frames:v 1 docs/media/md-search.png
ffmpeg -loglevel error -y -ss 4.5 -i docs/media/md-view.gif -frames:v 1 docs/media/md-view.png
# demo: the Screenshot after `t` catches the search prompt opening; the stills are cut from the gif.
for f in demo demo-light; do ffmpeg -loglevel error -y -ss 5.8 -i docs/media/$f.gif -frames:v 1 docs/media/$f-callbacks.png; done
rm -rf "$d"
