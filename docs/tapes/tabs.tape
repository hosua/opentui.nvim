Output docs/media/tabs.gif
Set Shell "bash"
Set FontSize 14
Set Width 1400
Set Height 760
Set TypingSpeed 60ms
Hide
Sleep 2s
Type "cd /tmp/opentui-demo && OPENTUI_THEME=catppuccin nvim --clean -u $OPENTUI_ROOT/docs/tapes/init.lua"
Enter
Sleep 5s
Type ":set cmdheight=3" Enter
Show
Type ":OpenTUI demo tabs" Enter
Sleep 2500ms
Sleep 1s
Screenshot docs/media/tabs.png
Sleep 1s
Type "j"
Sleep 500ms
Type "2"
Sleep 800ms
Type "jj"
Sleep 600ms
Type "r"
Sleep 400ms
Screenshot docs/media/tabs-busy.png
Sleep 2s
Type "3"
Sleep 2s
Type "j"
Sleep 1500ms
Screenshot docs/media/tabs-cleanup.png
Sleep 1s
Type "1"
Sleep 800ms
Type "2"
Sleep 800ms
Type "q"
Sleep 1s
