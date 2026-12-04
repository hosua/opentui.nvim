Output docs/media/confirm.gif
Set Shell "bash"
Set FontSize 14
Set Width 1400
Set Height 760
Set TypingSpeed 60ms
Hide
Sleep 2s
Type "cd /tmp/opentui-demo && OPENTUI_THEME=catppuccin nvim --clean -u $OPENTUI_ROOT/docs/tapes/init.lua" Enter
Sleep 5s
Type ":set cmdheight=3" Enter
Show
Type ":OpenTUI demo confirm" Enter
Sleep 2500ms
Sleep 1s
Screenshot docs/media/confirm.png
Sleep 2s
Type "k"
Sleep 1500ms
Sleep 1s
Screenshot docs/media/confirm-danger.png
Sleep 2s
Type "j"
Sleep 600ms
Type "n"
Sleep 2500ms
