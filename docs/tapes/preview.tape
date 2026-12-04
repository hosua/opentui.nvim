Output docs/media/preview.gif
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
Type ":OpenTUI demo preview" Enter
Sleep 2500ms
Sleep 1s
Screenshot docs/media/preview.png
Sleep 1s
Type "j"
Sleep 1500ms
Type "j"
Sleep 1500ms
Screenshot docs/media/preview-diff.png
Sleep 1s
Type "j"
Sleep 1200ms
Type "j"
Sleep 1500ms
Screenshot docs/media/preview-error.png
Sleep 1s
Type "p"
Sleep 1s
Type "p"
Sleep 1s
Type "q"
Sleep 1s
