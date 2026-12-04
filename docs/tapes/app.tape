Output docs/media/app.gif
Set Shell "bash"
Set FontSize 14
Set Width 1400
Set Height 760
Set TypingSpeed 60ms
Hide
Sleep 2s
Type "cd /tmp/opentui-demo && OPENTUI_THEME=catppuccin XDG_STATE_HOME=/tmp/opentui-demo/state nvim --clean -u $OPENTUI_ROOT/docs/tapes/init.lua"
Enter
Sleep 5s
Type ":set cmdheight=3" Enter
Show
Type ":OpenTUI demo app" Enter
Sleep 2500ms
Sleep 1s
Screenshot docs/media/app.png
Type "c"
Sleep 1500ms
Sleep 1s
Screenshot docs/media/app-call.png
Type "x"
Sleep 1500ms
Sleep 1s
Screenshot docs/media/app-error.png
Type "t"
Sleep 800ms
Type "r"
Sleep 1500ms
Sleep 1s
Screenshot docs/media/app-resized.png
Type "l"
Sleep 800ms
Type "q"
Sleep 1s
Type ":OpenTUI log" Enter
Sleep 4s
Sleep 2s
Screenshot docs/media/app-log.png
Type "q"
Sleep 1s
