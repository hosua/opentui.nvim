Output docs/media/tree.gif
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
Type ":OpenTUI demo tree" Enter
Sleep 2500ms
Sleep 1s
Screenshot docs/media/tree.png
Sleep 1s
Type "jjj"
Sleep 400ms
Type "l"
Sleep 150ms
Screenshot docs/media/tree-loading.png
Sleep 2s
Screenshot docs/media/tree-opened.png
Sleep 1s
Type "j"
Type "l"
Sleep 1500ms
Type "h"
Sleep 600ms
Type "q"
Sleep 1s
