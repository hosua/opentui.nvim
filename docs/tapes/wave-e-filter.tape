# OPENTUI_ROOT=$PWD vhs docs/tapes/wave-e-filter.tape
Set Shell "bash"
Set FontSize 15
Set Width 1400
Set Height 700
Hide
Type `OPENTUI_THEME=catppuccin nvim --clean -u "$OPENTUI_ROOT/docs/tapes/init.lua" -c 'luafile $OPENTUI_ROOT/docs/tapes/pigments.lua'`
Enter
Sleep 2s
Type ":PigmentList"
Enter
Sleep 2s
Show
Type "/green"
Sleep 1s
Screenshot docs/media/wave-e-filter.png
Sleep 2s
Enter
Escape
Sleep 1s
Type " j D"
Sleep 2s
Screenshot docs/media/wave-e-confirm.png
Sleep 2s
