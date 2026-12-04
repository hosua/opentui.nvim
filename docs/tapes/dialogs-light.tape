Output docs/media/dialogs-light.gif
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
Type ":OpenTUI demo confirm" Enter
Sleep 2500ms
Sleep 1s
Screenshot docs/media/confirm-light.png
Sleep 2s
Type "k"
Sleep 600ms
Type "j"
Escape
Sleep 800ms
Type ":OpenTUI demo input" Enter
Sleep 2500ms
Type "a b"
Sleep 1500ms
Sleep 1s
Screenshot docs/media/input-light.png
Sleep 2s
Escape
Sleep 800ms
Type ":OpenTUI demo form" Enter
Sleep 2500ms
Type "jj"
Sleep 600ms
Sleep 1s
Screenshot docs/media/form-light.png
Sleep 2s
Escape
Sleep 800ms
