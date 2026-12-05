# OPENTUI_ROOT=$PWD vhs docs/tapes/wave-e-pages.tape (needs a built host)
Set Shell "bash"
Set FontSize 15
Set Width 1400
Set Height 700
Hide
Type `OPENTUI_THEME=catppuccin nvim --clean -u "$OPENTUI_ROOT/docs/tapes/init.lua" -c 'luafile $OPENTUI_ROOT/docs/tapes/pigments.lua'`
Enter
Sleep 2s
Type ":PigmentPage md"
Enter
Sleep 2s
Show
Tab
Sleep 1s
Enter
Sleep 1s
Screenshot docs/media/wave-e-page.png
Sleep 2s
Type "q"
Sleep 1s
Type ":PigmentPage tree"
Enter
Sleep 2s
Type "l"
Sleep 1s
Screenshot docs/media/wave-e-app-tree.png
Sleep 2s
Type "q"
Sleep 1s
Type ":PigmentPage list"
Enter
Sleep 2s
Screenshot docs/media/wave-e-app-list.png
Sleep 2s
