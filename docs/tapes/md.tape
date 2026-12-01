Output docs/media/md.gif
Set Shell "bash"
Set FontSize 14
Set Width 1200
Set Height 640
Set TypingSpeed 60ms
Hide
Sleep 2s
Type "cd /tmp/opentui-demo && nvim --clean -u $OPENTUI_ROOT/docs/tapes/init.lua" Enter
Sleep 5s
Show
Type ":OpenTUI md doc.md" Enter
Sleep 2s
Screenshot docs/media/md.png
Type "jjjj"
Sleep 600ms
Type "G"
Sleep 800ms
Type "gg"
Sleep 600ms
Type "/Section 3" Enter
Sleep 800ms
Type "q"
Sleep 800ms
