Output docs/media/input.gif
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
Type ":OpenTUI demo input" Enter
Sleep 2500ms
Sleep 1s
Screenshot docs/media/input.png
Sleep 2s
Type "a b"
Sleep 1500ms
Sleep 1s
Screenshot docs/media/input-error.png
Sleep 2s
Backspace 3
Sleep 300ms
Ctrl+u
Type "f"
Sleep 400ms
Tab
Sleep 1500ms
Sleep 1s
Screenshot docs/media/input-complete.png
Sleep 2s
Tab
Sleep 600ms
Enter
Sleep 2500ms
