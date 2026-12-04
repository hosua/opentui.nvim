# OPENTUI_ROOT=$PWD vhs docs/tapes/wave-e-panes.tape
Set Shell "bash"
Set FontSize 15
Set Width 1400
Set Height 700
Hide
Type `OPENTUI_THEME=catppuccin nvim --clean -u "$OPENTUI_ROOT/docs/tapes/init.lua" -c 'luafile $OPENTUI_ROOT/docs/tapes/pigments.lua'`
Enter
Sleep 2s
Type ":PigmentTable"
Enter
Sleep 2s
Show
Sleep 1s
Screenshot docs/media/wave-e-markdown.png
Sleep 2s
Type "jS"
Sleep 1s
Screenshot docs/media/wave-e-styled.png
Sleep 2s
Type "q"
Sleep 1s
Type ":PigmentTabs"
Enter
Sleep 3s
Screenshot docs/media/wave-e-added-tab.png
Sleep 2s
