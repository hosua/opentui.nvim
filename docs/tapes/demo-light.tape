Output docs/media/demo-light.gif
Set Shell "bash"
Set FontSize 14
Set Width 1400
Set Height 760
Set TypingSpeed 60ms
Hide
Sleep 2s
Type "cd /tmp/opentui-demo && OPENTUI_THEME=one_light nvim --clean -u $OPENTUI_ROOT/docs/tapes/init.lua" Enter
Sleep 5s
Type ":set cmdheight=3" Enter
Show
Type ":OpenTUI demo" Enter
Sleep 2500ms
Screenshot docs/media/demo-light.png
Type "jjj"
Sleep 600ms
Space
Sleep 600ms
Type "j"
Space
Sleep 600ms
Type "t"
Sleep 1200ms
Screenshot docs/media/demo-light-callbacks.png
Type "/Keym" Enter
Sleep 1s
Type "za"
Sleep 800ms
Type "q"
Sleep 800ms
