Output docs/media/panes-light.gif
Set Shell "bash"
Set FontSize 14
Set Width 1400
Set Height 760
Set TypingSpeed 60ms
Hide
Sleep 2s
Type "cd /tmp/opentui-demo && OPENTUI_THEME=one_light nvim --clean -u $OPENTUI_ROOT/docs/tapes/init.lua"
Enter
Sleep 5s
Type ":set cmdheight=3" Enter
Show
Type ":OpenTUI demo preview" Enter
Sleep 2500ms
Type "jj"
Sleep 2s
Screenshot docs/media/preview-light.png
Sleep 1s
Type "q"
Sleep 800ms
Type ":OpenTUI demo tabs" Enter
Sleep 2500ms
Type "2"
Sleep 1s
Type "r"
Sleep 500ms
Screenshot docs/media/tabs-light.png
Sleep 2s
Type "q"
Sleep 800ms
Type ":OpenTUI demo table" Enter
Sleep 2500ms
Type "ssss"
Sleep 1s
Screenshot docs/media/table-light.png
Sleep 1s
Type "q"
Sleep 800ms
