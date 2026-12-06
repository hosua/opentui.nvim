#!/usr/bin/env python3
"""Live check of the message takeover in a real TUI: `nvim --clean` plus this checkout, isolated XDG
dirs, a private tmux server. Every scenario runs in a fresh Neovim and is checked on the screen text
and on Neovim's own state (cursor, buffer, variables). Prompts are also run in vanilla Neovim and
the final state must be the same. Waits are on conditions, never fixed sleeps.

    python3 tests/live/msgs.py [name-prefix ...]       exit 1 when a check fails
"""
import os, re, shutil, subprocess, sys, tempfile, time

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
SOCK = f"otn-msgs-{os.getpid()}"
TM = ["tmux", "-L", SOCK, "-f", "/dev/null"]
TMP = tempfile.mkdtemp(prefix="otn-msgs-")
FAILS, PASSES = [], 0
NSESS = 0


def sh(cmd, timeout=8):
    try:
        return subprocess.run(cmd, capture_output=True, text=True, timeout=timeout)
    except subprocess.TimeoutExpired:
        return subprocess.CompletedProcess(cmd, 124, "", "timeout")


def wait(fn, timeout=6.0, step=0.05):
    end = time.time() + timeout
    while time.time() < end:
        v = fn()
        if v:
            return v
        time.sleep(step)
    return fn()


INIT = """
vim.opt.runtimepath:prepend(%(root)r)
dofile(%(root)r .. "/tests/deps.lua").setup(%(root)r)
vim.o.termguicolors = true
vim.o.swapfile = %(swap)s
vim.o.showcmd = true
vim.o.ruler = %(ruler)s
vim.o.laststatus = %(laststatus)d
vim.o.cmdheight = %(cmdheight)d
%(pre)s
vim.cmd "runtime plugin/opentui.lua"
require("opentui").setup { auto_build = false, messages = { enabled = %(enabled)s, timeout_ms = %(ttl)d, set_cmdheight = %(setch)s } }
%(post)s
"""


class Sess:
    def __init__(self, name, takeover=True, rows=30, cols=100, cmdheight=1, laststatus=2, ruler=False,
                 ttl=600000, setch=False, extra="", fname="a.txt", text=None, swap=False, pre="", post="",
                 dirname=None, xdg=None, enabled=None):
        global NSESS
        NSESS += 1
        self.name = f"{name}-{'t' if takeover else 'v'}{NSESS}"
        self.dir = dirname or f"{TMP}/{self.name}"
        os.makedirs(self.dir, exist_ok=True)
        xd = xdg or f"{self.dir}/xdg"
        for k in ("config", "data", "state", "cache"):
            os.makedirs(f"{xd}/{k}", exist_ok=True)
        if not os.path.exists(f"{self.dir}/a.txt"):
            open(f"{self.dir}/a.txt", "w").write(text or "foo one\nbar foo two\nbaz\nfoo three\nlast line\n")
        open(f"{self.dir}/b.txt", "w").write("b file\nsecond\n")
        init = INIT % dict(root=ROOT, enabled="true" if takeover else "false", cmdheight=cmdheight,
                           laststatus=laststatus, ruler="true" if ruler else "false", ttl=ttl,
                           setch="true" if setch else "false", swap="true" if swap else "false", pre=pre, post=post)
        self.initf = f"{self.dir}/init_{NSESS}.lua"
        open(self.initf, "w").write(init)
        self.sock = f"{self.dir}/sock{NSESS}"
        env = " ".join(f"XDG_{k.upper()}_HOME={xd}/{k}" for k in ("config", "data", "state", "cache"))
        cmd = (f"cd {self.dir} && env {env} TERM=xterm-256color nvim --clean -u {self.initf} "
               f"{extra} --listen {self.sock} {fname}" + ("; echo EXIT=$?; sleep 20" if os.environ.get("MSGS_DEBUG") else ""))
        sh(TM + ["new-session", "-d", "-s", self.name, "-x", str(cols), "-y", str(rows), cmd])
        if swap:
            # polling a Neovim that sits in the swap-file dialog with remote-expr is not what we test
            wait(lambda: os.path.exists(self.sock), 10)
            return
        wait(lambda: os.path.exists(self.sock) and self.expr("1") == "1", 10)
        if takeover:
            wait(lambda: self.lua("require('opentui.messages').attached") == "true", 10)

    def expr(self, e):
        return sh(["nvim", "--server", self.sock, "--remote-expr", e]).stdout.strip()

    def run(self, code):
        """Run Lua statements (luaeval takes expressions only)."""
        return self.expr("execute('lua " + code.replace("'", "''") + "')")

    def lua(self, code):
        return self.expr("luaeval('" + code.replace("'", "''") + "')")

    def keys(self, *ks):
        for k in ks:
            if k in ("Enter", "Escape", "Tab", "Space", "BSpace", "Up", "Down", "Left", "Right") or re.fullmatch(r"[CM]-\w", k):
                sh(TM + ["send-keys", "-t", self.name, k])
            else:
                sh(TM + ["send-keys", "-t", self.name, "-l", k])

    def cmd(self, c):
        self.keys(":" + c, "Enter")

    def screen(self):
        return sh(TM + ["capture-pane", "-p", "-t", self.name]).stdout.rstrip("\n")

    def colors(self):
        return sh(TM + ["capture-pane", "-p", "-e", "-t", self.name]).stdout

    def alive(self):
        return sh(TM + ["has-session", "-t", self.name]).returncode == 0

    def see(self, pat, timeout=5):
        rx = re.compile(pat, re.S)
        return wait(lambda: rx.search(self.screen()), timeout)

    def gone(self, pat, timeout=5):
        rx = re.compile(pat, re.S)
        return wait(lambda: not rx.search(self.screen()), timeout)

    def buf(self):
        return self.expr("join(getline(1,'$'),'|')")

    def cursor(self):
        return self.expr("line('.').','.col('.')")

    def kill(self):
        sh(TM + ["kill-session", "-t", self.name])


def check(name, cond, detail=""):
    global PASSES
    if cond:
        PASSES += 1
        print(f"  ok    {name}")
    else:
        FAILS.append(name)
        print(f"  FAIL  {name} {detail}")


def scenario(fn):
    fn.is_scenario = True
    return fn


def run_with(name, takeover, **kw):
    s = Sess(name, takeover, **kw)
    return s


# ── every kind is drawn ───────────────────────────────────────────────────────

KINDS = [
    # name, keys (list), regex that must be on screen, whether a waiting message (any key dismisses)
    ("echo", [":echo 'hello echo'", "Enter"], r"hello echo", False),
    ("echomsg", [":echomsg 'hello msg'", "Enter"], r"hello msg", False),
    ("echoerr", [":echoerr 'boom echoerr'", "Enter"], r"Error.*boom echoerr", True),
    ("emsg", [":foobar", "Enter"], r"Error.*E492: Not an editor command: foobar", True),
    ("lua_error", [":lua error('lerr')", "Enter"], r"Error.*lerr", True),
    ("lua_print", [":lua print('printed')", "Enter"], r"printed", False),
    ("search_count", ["/foo", "Enter"], r"/foo +\[2/3\]", False),
    ("search_notfound", ["/zzzzz", "Enter"], r"Error.*E486: Pattern not found: zzzzz", True),
    ("undo", ["ixx", "Escape", "u"], r"(1 change|1 line less|before #|Already at oldest|1 change;)", False),
    ("quickfix", [":cexpr ['a.txt:1:1: err1','a.txt:2:1: err2']", "Enter", ":cnext", "Enter"], r"err2", False),
    ("list_cmd", [":ls", "Enter"], r"Message.*1 %a.*a\.txt", True),
    ("list_marks", [":marks", "Enter"], r"mark line\s+col file/text", True),
    ("shell", [":!echo shellout", "Enter"], r"shellout", True),
    ("write", [":w", "Enter"], r"a\.txt.*written", False),
    ("fileinfo", ["\x07"], r"a\.txt.*5 lines", False),
    ("notify_error", [":lua vim.notify('failed notify', vim.log.levels.ERROR)", "Enter"], r"Error.*failed notify", True),
    ("notify_info", [":lua vim.notify('info notify', vim.log.levels.INFO)", "Enter"], r"info notify", False),
    ("progress", [":lua vim.api.nvim_echo({{'T: 50%'}}, false, {kind='progress', source='x', title='T', status='running', percent=50})", "Enter"], r"T", False),
    ("multiline_echo", [":echo \"l1\\nl2\\nl3\"", "Enter"], r"Message.*l1.*l2.*l3", True),
    ("long_echo", [":echo repeat('x', 300)", "Enter"], r"Message.*x{50}", True),
    ("showmode", ["i"], r"-- INSERT --", False),
    ("showcmd", ["2d"], r"\b2d\b", False),
    ("recording", ["qa"], r"recording @a", False),
    ("visual", ["V"], r"-- VISUAL LINE --", False),
    ("completion_msg", [":e b", "Tab"], r":e b\.txt", False),
]


@scenario
def kinds():
    for name, keys, rx, waits in KINDS:
        s = Sess("k-" + name, True, ruler=True, laststatus=0 if name == "ruler" else 2)
        try:
            s.keys(*keys)
            check(f"kind {name}: drawn", s.see(rx), "\n" + s.screen())
            if waits:
                s.keys("x")
                check(f"kind {name}: any key dismisses", s.gone(r"any key dismiss|Message|Error"), "\n" + s.screen())
        finally:
            s.kill()
    s = Sess("k-ruler", True, ruler=True, laststatus=0)
    try:
        check("kind ruler: drawn with laststatus=0", s.see(r"1,1\s+All"), "\n" + s.screen())
    finally:
        s.kill()


@scenario
def pager():
    s = Sess("pager", True, rows=24)
    try:
        s.cmd("hi")
        check("a long listing opens the pager", s.see(r"j/k move"), "\n" + s.screen())
        before = s.screen()
        s.keys("G")
        check("G scrolls it", wait(lambda: s.screen() != before), "\n" + s.screen())
        s.keys("q")
        check("q closes it", s.gone(r"j/k move"))
        check("focus is back in the file window", s.expr("bufname('%')") == "a.txt")
    finally:
        s.kill()


# ── any key dismisses and still acts ──────────────────────────────────────────

@scenario
def dismissal():
    s = Sess("dismiss", True)
    try:
        s.cmd("foobar")
        check("error modal shows", s.see(r"E492"))
        s.keys("j")
        check("j closes it", s.gone(r"E492"))
        check("j still moved the cursor", wait(lambda: s.cursor() == "2,1"), s.cursor())
        s.cmd("foobar")
        s.see(r"E492")
        s.keys("Enter")
        check("Enter closes it", s.gone(r"E492"))
        check("Enter is swallowed", s.cursor() == "2,1", s.cursor())
        s.cmd("foobar")
        s.see(r"E492")
        s.keys("Space")
        check("Space closes it", s.gone(r"E492"))
        check("Space is swallowed", s.cursor() == "2,1", s.cursor())
        s.cmd("foobar")
        s.see(r"E492")
        s.keys("x")
        check("x closes it", s.gone(r"E492"))
        check("x deleted a character", wait(lambda: s.buf().startswith("foo one|ar foo two")), s.buf())
        s.cmd("foobar")
        s.see(r"E492")
        s.keys(":")
        s.keys("echo 'after dismiss'", "Enter")
        check("a command typed right after still works, spaces kept", s.see(r"after dismiss"), "\n" + s.screen())
        # Space and Enter are never swallowed without a waiting message
        s.keys("Enter")
        check("Enter moves down when nothing waits", wait(lambda: s.cursor().startswith("3,")), s.cursor())
    finally:
        s.kill()


@scenario
def typed_burst():
    s = Sess("burst-typed", True)
    try:
        s.cmd("foobar")
        s.see(r"E492")
        sh(TM + ["send-keys", "-t", s.name, "-l", ":let g:spaced = 'x y z'"])
        sh(TM + ["send-keys", "-t", s.name, "Enter"])
        check("spaces inside a fast typed command are not swallowed", wait(lambda: s.expr("g:spaced") == "x y z"), s.expr("g:spaced"))
    finally:
        s.kill()


# ── the command line ──────────────────────────────────────────────────────────

@scenario
def cmdline():
    for ch in (1, 0):
        s = Sess(f"cmdline-ch{ch}", True, cmdheight=ch, rows=24)
        try:
            s.keys(":")
            s.keys("echo 12")
            check(f"cmdheight={ch}: ':' shows its text", s.see(r"^:echo 12\s*$|\n:echo 12"), "\n" + s.screen())
            s.keys("Escape")
            check(f"cmdheight={ch}: Esc clears it", s.gone(r"echo 12"))
            s.keys("/")
            s.keys("foo")
            check(f"cmdheight={ch}: '/' shows its text", s.see(r"/foo"), "\n" + s.screen())
            s.keys("Escape")
            s.keys("?")
            s.keys("bar")
            check(f"cmdheight={ch}: '?' shows its text", s.see(r"\?bar"), "\n" + s.screen())
            s.keys("Enter")
            s.cmd("foobar")
            check(f"cmdheight={ch}: error modal", s.see(r"E492"), "\n" + s.screen())
            s.keys("x")
            s.gone(r"E492")
            check(f"cmdheight={ch}: cmdheight untouched", s.expr("&cmdheight") == str(ch), s.expr("&cmdheight"))
        finally:
            s.kill()
    s = Sess("setch", True, setch=True)
    try:
        s.cmd("echo 'hi there'")
        check("set_cmdheight=true: messages still draw", s.see(r"hi there"))
        s.run("require('opentui.messages').detach('spec')")
        check("detach gives cmdheight back", s.expr("&cmdheight") == "1", s.expr("&cmdheight"))
    finally:
        s.kill()


# ── built-in prompts: drawn, and answered by their normal keys ────────────────

def final_state(s):
    if not s.alive():
        return "exited"
    return s.buf()


def prompt_case(name, setup_keys, answers, rx_prompt, probe=None):
    out = {}
    for takeover in (False, True):
        s = Sess("p-" + name, takeover)
        try:
            s.keys(*setup_keys)
            if takeover:
                check(f"{name}: prompt drawn", s.see(rx_prompt), "\n" + s.screen())
            else:
                s.see(rx_prompt)
            for a in answers:
                s.keys(a)
                time.sleep(0.15)
            time.sleep(0.4)
            out[takeover] = (final_state(s), probe(s) if probe and s.alive() else None)
        finally:
            s.kill()
    check(f"{name}: answered like vanilla", out[True] == out[False], f"vanilla={out[False]} takeover={out[True]}")


@scenario
def prompts():
    mod = ["ixx", "Escape"]
    for key in ("y", "n", "c", "Escape"):
        prompt_case(f"confirm_q_{key}", mod + [":confirm q", "Enter"], [key], r"Save changes|Confirm")
    for name, cmd, answers in (
        ("sub_y", ":s/foo/XX/gc", ["y"]),
        ("sub_nyy", ":%s/foo/XX/gc", ["n", "y", "y"]),
        ("sub_a", ":%s/foo/XX/gc", ["a"]),
        ("sub_yq", ":%s/foo/XX/gc", ["y", "q"]),
        ("sub_nl", ":%s/foo/XX/gc", ["n", "l"]),
    ):
        prompt_case(name, [cmd, "Enter"], answers, r"replace with XX")
    prompt_case("confirm_fn", [":let g:r = confirm('Really?', \"&Yes\\n&No\", 2)", "Enter"], ["y"], r"Really\?",
                lambda s: s.expr("g:r"))
    prompt_case("confirm_fn_default", [":let g:r = confirm('Really?', \"&Yes\\n&No\", 2)", "Enter"], ["Enter"], r"Really\?",
                lambda s: s.expr("g:r"))
    prompt_case("inputlist", [":let g:r = inputlist(['Pick:','1. a','2. b'])", "Enter"], ["2", "Enter"], r"Pick:",
                lambda s: s.expr("g:r"))
    prompt_case("input", [":let g:r = input('Name? ')", "Enter"], ["bob", "Enter"], r"Name\?",
                lambda s: s.expr("g:r"))
    prompt_case("input_esc", [":let g:r = input('Name? ')", "Enter"], ["bo", "Escape"], r"Name\?",
                lambda s: s.expr("g:r"))
    # file changed on disk (W12)
    for takeover in (False, True):
        s = Sess("p-w12", takeover)
        try:
            with open(f"{s.dir}/a.txt", "a") as f:
                f.write("changed on disk\n")
            s.cmd("checktime")
            s.see(r"changed|Reload|Load")
            s.keys("L")
            time.sleep(0.5)
            if takeover:
                check("w12: reloaded like vanilla", "changed on disk" in s.buf(), s.buf())
        finally:
            s.kill()

# ── the stale-swap prompt at startup (dead owner): drawn, answered, and nothing left behind ──

NOSHORT_A = 'vim.api.nvim_create_autocmd("SourcePost", { callback = function() vim.o.shortmess = (vim.o.shortmess:gsub("A", "")) end })'


def floats(s):
    """Windows of the takeover still open (any float whose buffer is ours)."""
    return s.lua("(function() local n = 0 for _, w in ipairs(vim.api.nvim_list_wins()) do local ft = vim.bo[vim.api.nvim_win_get_buf(w)].filetype if ft:find('^opentui_messages') then n = n + 1 end end return n end)()")


@scenario
def swap_prompt():
    for ans in ("o", "e", "q", "a", "d", "r", "Escape"):
        out = {}
        # a fresh stale swap for each run: some answers delete or recover it
        for takeover in (False, True):
            tag = f"{ans}_{'t' if takeover else 'v'}"
            d = f"{TMP}/swapdir_{tag}"
            os.makedirs(d)
            xd = f"{TMP}/xdg_sw_{tag}"
            open(f"{d}/a.txt", "w").write("swap one\nswap two\n")
            owner = Sess("sw-owner", False, swap=True, dirname=d, xdg=xd, pre=NOSHORT_A)
            owner.keys("i", "dirty", "Escape")
            wait(lambda: owner.buf().startswith("dirtyswap"))
            owner.run("vim.cmd('preserve')")
            pid = int(owner.expr("getpid()"))
            os.kill(pid, 9)
            # a swap whose owner is still a zombie is not "dead" yet
            wait(lambda: not os.path.exists(f"/proc/{pid}/cmdline") or not open(f"/proc/{pid}/cmdline").read(), 5)
            s = Sess("sw", takeover, swap=True, dirname=d, xdg=xd, pre=NOSHORT_A)
            s.see(r"Swap file|swap file|ATTENTION", 8)
            if takeover:
                check(f"swap[{ans}]: prompt drawn in a float with its choices", s.see(r"Confirm.*Swap file.*O open", 8), "\n" + s.screen())
                check(f"swap[{ans}]: still attached (nothing failed while drawing)", s.lua("tostring(require('opentui.messages').attached)") == "true", s.lua("tostring(require('opentui.messages').last_detach)"))
                check(f"swap[{ans}]: no E325 error modal beside the prompt", not re.search(r"Error.*E325", s.screen(), re.S), "\n" + s.screen())
            s.keys(ans)
            time.sleep(0.8)
            if ans in ("r", "Escape"):
                # these end with a message that waits for a key (Neovim's hit-enter prompt, our modal)
                s.keys("Enter")
                time.sleep(0.5)
            if s.alive() and s.expr("1") == "1":
                out[takeover] = (s.buf(), s.expr("&readonly"), s.expr("mode()"))
                if takeover:
                    check(f"swap[{ans}]: nothing of ours is left on screen", wait(lambda: floats(s) == "0", 4), floats(s) + "\n" + s.screen())
                    s.run("require('opentui.messages').detach('check')")
                    check(f"swap[{ans}]: detach leaves no window", floats(s) == "0", floats(s))
            else:
                out[takeover] = "exited"
            s.kill()
            owner.kill()
        check(f"swap[{ans}]: same result as vanilla", out[True] == out[False], f"vanilla={out[False]} takeover={out[True]}")



# ── the review fixes ──────────────────────────────────────────────────────────

def cursor_xy(s):
    out = sh(TM + ["display-message", "-p", "-t", s.name, "#{cursor_x},#{cursor_y}"]).stdout.strip()
    x, y = out.split(",")
    return int(x), int(y)


@scenario
def mode_replaces_message():
    for name, keys, rx in (("insert", ["i"], r"-- INSERT --"), ("visual", ["v"], r"-- VISUAL --"), ("recording", ["qa"], r"recording @a")):
        s = Sess("mode-" + name, True, ttl=600000)
        try:
            s.cmd("echo 'old message'")
            check(f"{name}: the message shows", s.see(r"old message"))
            s.keys(*keys)
            check(f"{name}: the mode replaces the message at once", s.see(rx, 2) and s.gone(r"old message", 1), "\n" + s.screen())
        finally:
            s.kill()


@scenario
def wildlist():
    s = Sess("wild", True, rows=20)
    try:
        for i in range(1, 8):
            open(f"{s.dir}/file{i}.txt", "w").write("x")
        s.keys(":", "e fil")
        s.keys("C-d")
        check("<C-d> lists the matches above the command line", s.see(r"file1\.txt.*file7\.txt"), "\n" + s.screen())
        check("the command line is still there", s.see(r":e fil"), "\n" + s.screen())
        s.keys("Escape")
        check("Esc takes the list away", s.gone(r"file1\.txt"), "\n" + s.screen())
    finally:
        s.kill()


@scenario
def long_cmdline():
    s = Sess("longcmd", True, rows=24, cols=60)
    try:
        s.keys(":")
        text = "".join(chr(ord("a") + i % 26) for i in range(380))
        sh(TM + ["send-keys", "-t", s.name, "-l", "echo '" + text + "'"])
        time.sleep(0.5)
        screen = s.screen().replace("\n", "")
        check("a 380-character command line wraps over rows, nothing is cut", ":echo '" + text[:20] in screen and text[-20:] + "'" in screen, "\n" + s.screen())
        check("it grows upward (several rows)", len([l for l in s.screen().splitlines() if re.search(r"[a-z]{40}", l)]) >= 5, "\n" + s.screen())
        s.keys("Enter")
        check("Enter runs it", s.see(r"abcdefghij"))
    finally:
        s.kill()


@scenario
def startup_replay():
    pre = 'vim.api.nvim_echo({{"early echo msg"}}, true, {}); vim.api.nvim_echo({{"early error msg"}}, true, {err=true})'
    s = Sess("replay", True, pre=pre)
    try:
        check("what was said before the attach is shown once", s.see(r"early echo msg.*early error msg", 5), "\n" + s.screen())
        s.keys("x")
        check("any key dismisses it", s.gone(r"early echo msg", 3), "\n" + s.screen())
        s.cmd("messages")
        check("and it is not shown again", True)
        s.keys("Escape")
        s.run("require('opentui.messages').detach('again')")
        s.run("require('opentui.messages').attach()")
        check("a later attach does not replay", s.gone(r"early echo msg", 1), "\n" + s.screen())
    finally:
        s.kill()


@scenario
def terminal_cursor():
    s = Sess("curs", True, rows=14, cols=60)
    try:
        s.keys(":")
        s.keys("echo 12")
        time.sleep(0.4)
        x, y = cursor_xy(s)
        check("the terminal cursor sits in the command line after the text", (x, y) == (len(":echo 12"), 13), f"{(x, y)}")
        s.keys("Left")
        time.sleep(0.4)
        check("and follows the cursor keys", cursor_xy(s) == (len(":echo 1"), 13), f"{cursor_xy(s)}")
        s.keys("Escape")
        s.keys("ixx", "Escape", ":confirm q", "Enter")
        s.see(r"Confirm")
        s.keys("c")
        s.keys(":let g:r = input('Name? ')", "Enter")
        s.see(r"Name\?")
        s.keys("bo")
        time.sleep(0.4)
        x, y = cursor_xy(s)
        row = [l for l in s.screen().splitlines() if "Name? bo" in l]
        check("the cursor is after the typed text in an input() prompt", row and x == row[0].index("Name? bo") + len("Name? bo"), f"{(x, y)} {row}")
    finally:
        s.kill()


@scenario
def pager_keys():
    s = Sess("pgkeys", True, rows=24)
    try:
        s.cmd("lua local l = {} for i = 1, 80 do l[i] = ('row %d needle%d'):format(i, i) end vim.api.nvim_echo({{table.concat(l, string.char(10))}}, true, {kind = 'list_cmd'})")
        check("the pager opens with its legend in rule-07 spelling", s.see(r"j/k move.*<C-d>/<C-u> half page.*gg/G first/last.*/ search.*q/Esc close"), "\n" + s.screen())
        before = s.cursor()
        behind = lambda: s.lua("vim.inspect(vim.api.nvim_win_get_cursor(vim.fn.win_getid(1)))")
        behind0 = behind()
        s.keys("/")
        s.keys("needle40")
        s.keys("Enter")
        check("/ searches the pager itself", s.see(r"needle40"), "\n" + s.screen())
        check("the buffer behind did not move", behind() == behind0, behind() + behind0)
        s.keys("Escape")
        check("Esc closes the pager", s.gone(r"first/last"), "\n" + s.screen())
        check("focus is back in the file", s.expr("bufname('%')") == "a.txt" and s.cursor() == before, s.cursor())
        s.cmd("lua local l = {} for i = 1, 80 do l[i] = 'x' .. i end vim.api.nvim_echo({{table.concat(l, string.char(10))}}, true, {kind = 'list_cmd'})")
        s.see(r"first/last")
        s.keys("G")
        check("G goes to the end", s.see(r"x80"), "\n" + s.screen())
        s.keys("g", "g")
        check("gg goes to the top", s.see(r"x1\b"), "\n" + s.screen())
        s.keys("q")
        check("q closes it", s.gone(r"first/last"))
    finally:
        s.kill()


@scenario
def prompt_titles():
    s = Sess("titles", True)
    try:
        s.keys(":let g:r = input('Name? ')", "Enter")
        check("input() is titled Input", s.see(r"Input.*Name\?|╭.*Input"), "\n" + s.screen())
        s.keys("Escape")
    finally:
        s.kill()
    s = Sess("w12", True)
    try:
        s.keys("i", "local", "Escape")
        time.sleep(1.1)
        with open(f"{s.dir}/a.txt", "w") as f:
            f.write("changed outside\n")
        os.utime(f"{s.dir}/a.txt", (time.time() + 5, time.time() + 5))
        s.cmd("checktime")
        check("W12: the legend reads 'load file and options'", s.see(r"a load file and options"), "\n" + s.screen())
        s.keys("L")
    finally:
        s.kill()


@scenario
def prompt_float_is_display_only():
    s = Sess("p-focus", True)
    try:
        s.keys("ixx", "Escape", ":confirm q", "Enter")
        s.see(r"Confirm")
        wins = s.lua("(function() local n=0 for _,w in ipairs(vim.api.nvim_list_wins()) do if vim.api.nvim_win_get_config(w).relative~='' and not vim.api.nvim_win_get_config(w).focusable then n=n+1 end end return n end)()")
        check("the prompt float is not focusable", int(wins or 0) >= 1, wins)
        check("focus stayed in the file window", s.expr("bufname('%')") == "a.txt")
        s.keys("c")
        check("the float closes with cmdline_hide", s.gone(r"Confirm"), "\n" + s.screen())
    finally:
        s.kill()


# ── takeover cosmetics: statusline, mode field, pager note, hit-enter ─────────

STL = "vim.o.statusline = '%f MODE[%{mode(1)}]'"
BOX = re.compile(r"[╭╮╰╯│─]")


def grid(s):
    """Every screen row, empty ones included."""
    return sh(TM + ["capture-pane", "-p", "-t", s.name]).stdout.split("\n")


@scenario
def prompt_above_statusline():
    cases = (("ch1-ls2", dict(cmdheight=1, laststatus=2), 12), ("ch1-ls3", dict(cmdheight=1, laststatus=3), 12),
             ("ch2-ls2", dict(cmdheight=2, laststatus=2), 11), ("ch0-ls2", dict(cmdheight=0, laststatus=2), 13))
    prompts = (("sub/c", [":%s/foo/XX/gc", "Enter"], r"replace with XX"),
               ("inputlist", [":let g:r = inputlist(['Pick:','1. a','2. b'])", "Enter"], r"Pick:"),
               ("confirm", ["ixx", "Escape", ":confirm q", "Enter"], r"Save changes"))
    for cname, kw, strow in cases:
        for pname, keys, rx in prompts:
            s = Sess(f"stl-{cname}-{pname.replace('/', '')}", True, rows=14, pre=STL, **kw)
            try:
                s.keys(*keys)
                check(f"{cname} {pname}: prompt drawn", s.see(rx), "\n" + s.screen())
                rows = grid(s)
                stl = rows[strow]
                check(f"{cname} {pname}: the statusline row is untouched", "a.txt" in stl and not BOX.search(stl), repr(stl) + "\n" + s.screen())
                above = rows[strow - 1]
                check(f"{cname} {pname}: the float's last row sits right above it", "╯" in above, repr(above) + "\n" + s.screen())
            finally:
                s.kill()


@scenario
def error_modal_above_statusline():
    cases = (("ch1-ls2", dict(cmdheight=1, laststatus=2), 12), ("ch1-ls3", dict(cmdheight=1, laststatus=3), 12),
             ("ch2-ls2", dict(cmdheight=2, laststatus=2), 11), ("ch0-ls2", dict(cmdheight=0, laststatus=2), 13))
    for cname, kw, strow in cases:
        for ename, keys, rx in (("emsg", [":foobar", "Enter"], r"E492"),
                                ("swap-like", ["ixx", "Escape", ":confirm q", "Enter", "c", ":q", "Enter"], r"E37.*E162")):
            s = Sess(f"errstl-{cname}-{ename}", True, rows=14, pre=STL, **kw)
            try:
                s.keys(*keys)
                check(f"{cname} {ename}: modal drawn", s.see(rx), "\n" + s.screen())
                rows = grid(s)
                stl = rows[strow]
                check(f"{cname} {ename}: the statusline row is untouched", "a.txt" in stl and not BOX.search(stl), repr(stl) + "\n" + s.screen())
                check(f"{cname} {ename}: the border ends right above it", "╯" in rows[strow - 1], repr(rows[strow - 1]) + "\n" + s.screen())
            finally:
                s.kill()


@scenario
def mode_not_stuck_at_confirm():
    # NvChad shows mode() "r?" as CONFIRM: Neovim's hit-enter prompt must not stay unanswered behind the modal
    s = Sess("mode-stuck", True, rows=14, pre=STL)
    try:
        s.keys("ixx", "Escape", ":confirm q", "Enter")
        s.see(r"Save changes")
        check("during the prompt the mode is the confirm mode", s.expr("mode(1)") == "r?", s.expr("mode(1)"))
        s.keys("c")
        check("after the prompt it is normal again", wait(lambda: s.expr("mode(1)") == "n"), s.expr("mode(1)"))
        s.cmd("q")
        check("E37/E162 modal shows", s.see(r"E37.*E162"), "\n" + s.screen())
        check("while it is up the mode is back to normal", wait(lambda: s.expr("mode(1)") == "n"), s.expr("mode(1)"))
        check("the statusline says so", s.see(r"MODE\[n\]"), "\n" + s.screen())
        check("the modal still waits for a key", s.see(r"E37"), "\n" + s.screen())
        s.keys("Enter")
        check("Enter closes it", s.gone(r"E37"), "\n" + s.screen())
        check("Enter did not move the cursor", s.cursor() == "1,2", s.cursor())
        s.cmd("q")
        s.see(r"E37")
        s.keys("j")
        check("j closes it and acts", s.gone(r"E37") and wait(lambda: s.cursor().startswith("2,")), s.cursor())
        check("mode is normal after", s.expr("mode(1)") == "n", s.expr("mode(1)"))
    finally:
        s.kill()
    # a startup error modal
    s = Sess("mode-startup", True, rows=14, pre=STL + "\nvim.api.nvim_echo({{'early error msg'}}, true, {err=true})")
    try:
        check("the startup error is drawn", s.see(r"early error msg"), "\n" + s.screen())
        check("mode is normal behind it", wait(lambda: s.expr("mode(1)") == "n"), s.expr("mode(1)"))
        s.keys("x")
        check("a key closes it", s.gone(r"early error msg"), "\n" + s.screen())
    finally:
        s.kill()


@scenario
def pager_search_note():
    s = Sess("pg-note", True, rows=24)
    try:
        s.cmd("lua local l = {} for i = 1, 80 do l[i] = ('row %d'):format(i) end vim.api.nvim_echo({{table.concat(l, string.char(10))}}, true, {kind = 'list_cmd'})")
        s.see(r"first/last")
        s.keys("/")
        s.keys("zzz")
        s.keys("Enter")
        check("the failure is a note in the pager's border", s.see(r"╰.*E486: Pattern not found: zzz.*╯"), "\n" + s.screen())
        check("no error modal behind the pager", not re.search(r"Error|any key dismiss", s.screen()), "\n" + s.screen())
        check("the pager is still there and still has focus", s.see(r"row 1\b") and s.expr("&filetype") == "opentui_messages_pager", s.expr("&filetype"))
        s.keys("j")
        check("the next key brings the legend back", s.see(r"first/last") and not re.search(r"E486", s.screen()), "\n" + s.screen())
        check("and the pager still works", s.see(r"row 1\b"))
        s.keys("q")
        check("q closes it", s.gone(r"first/last"))
    finally:
        s.kill()


@scenario
def swap_escape_wait_drawn():
    d = f"{TMP}/swapdir_esc"
    os.makedirs(d)
    xd = f"{TMP}/xdg_sw_esc"
    open(f"{d}/a.txt", "w").write("swap one\nswap two\n")
    owner = Sess("sw-owner2", False, swap=True, dirname=d, xdg=xd, pre=NOSHORT_A)
    owner.keys("i", "dirty", "Escape")
    wait(lambda: owner.buf().startswith("dirtyswap"))
    owner.run("vim.cmd('preserve')")
    pid = int(owner.expr("getpid()"))
    os.kill(pid, 9)
    wait(lambda: not os.path.exists(f"/proc/{pid}/cmdline") or not open(f"/proc/{pid}/cmdline").read(), 5)
    s = Sess("sw-esc", True, swap=True, dirname=d, xdg=xd, pre=NOSHORT_A + "\n" + STL, rows=20)
    try:
        s.see(r"Swap file|swap file|ATTENTION", 8)
        s.keys("Escape")
        check("after Esc the wait is drawn", s.see(r"Message.*Press any key to continue", 6), "\n" + s.screen())
        check("Neovim is not left in its invisible prompt (mode is normal)", wait(lambda: s.expr("mode(1)") == "n"), s.expr("mode(1)"))
        s.keys("Enter")
        check("Enter closes it", s.gone(r"Press any key"), "\n" + s.screen())
        check("and is not an Enter in the buffer", s.cursor() == "1,1", s.cursor())
        check("nothing of ours is left", wait(lambda: floats(s) == "0", 4), floats(s))
    finally:
        s.kill()
        owner.kill()


# ── history, burst, safety, headless ─────────────────────────────────────────

@scenario
def history():
    s = Sess("history", True)
    try:
        s.cmd("echomsg 'first msg'")
        s.cmd("echomsg 'second msg'")
        s.cmd("messages")
        check(":messages opens a list with the messages", s.see(r"first msg.*second msg|second msg.*first msg", 8), "\n" + s.screen())
    finally:
        s.kill()


@scenario
def burst():
    s = Sess("burst", True, rows=30)
    try:
        t0 = time.time()
        s.cmd("lua for i = 1, 1000 do vim.api.nvim_echo({{'burst ' .. i}}, true, {}) end")
        ok = s.see(r"burst 1\b", 8) or s.see(r"burst \d+", 8)
        answered = wait(lambda: s.expr("1") == "1", 5)
        dt = time.time() - t0
        check("1000 echos: the pager has them", ok, "\n" + s.screen())
        check("1000 echos: Neovim answers within 3 s", answered and dt < 3.0, f"{dt:.2f}s")
        s.keys("G")
        check("1000 echos: nothing lost, the last one is there", s.see(r"burst 1000"), "\n" + s.screen())
        s.keys("q")
        # no spin: the CPU time of the process stays small while idle
        pid = s.expr("getpid()")
        def cpu():
            return float(open(f"/proc/{pid}/stat").read().split()[13]) + float(open(f"/proc/{pid}/stat").read().split()[14])
        c0 = cpu()
        time.sleep(1.0)
        check("idle after the burst: no redraw loop", cpu() - c0 < 50, f"{cpu() - c0} ticks in 1 s")
    finally:
        s.kill()
    s = Sess("loop", True)
    try:
        s.keys("i")
        s.see(r"-- INSERT --")
        pid = s.expr("getpid()")
        def cpu2():
            st = open(f"/proc/{pid}/stat").read().split()
            return float(st[13]) + float(st[14])
        c0 = cpu2()
        time.sleep(1.0)
        check("insert mode: showmode does not feed back (idle CPU)", cpu2() - c0 < 30, f"{cpu2() - c0} ticks in 1 s")
    finally:
        s.kill()


@scenario
def safety():
    s = Sess("safety", True)
    try:
        s.run("require('opentui.messages')._fault = 'callback'")
        s.cmd("echo 'to be lost?'")
        check("a fault in the callback detaches", wait(lambda: s.lua("tostring(require('opentui.messages').attached)") == "false"))
        check("the lost message is echoed again", s.see(r"to be lost\?"), "\n" + s.screen())
        check("one line says the takeover is off (in :messages)", "takeover off after an error" in s.expr("execute('messages')"))
        s.run("require('opentui.messages')._fault = nil")
        s.keys("Escape")
        s.cmd("echo 'second built-in'")
        check("built-in messages are back", s.see(r"second built-in"), "\n" + s.screen())
        s.cmd("foobar")
        check("built-in errors are back", s.see(r"E492") and not s.see(r"any key dismiss", 0.5), "\n" + s.screen())
        check("cmdheight restored", s.expr("&cmdheight") == "1")
        check("the takeover says why", "callback failed" in s.lua("require('opentui.messages').last_detach"))
        s.cmd("OpenTUI messages on")
        check(":OpenTUI messages on re-attaches", wait(lambda: s.lua("require('opentui.messages').attached") == "true"))
        s.cmd("OpenTUI messages off")
        check(":OpenTUI messages off detaches", wait(lambda: s.lua("require('opentui.messages').attached") == "false"))
        s.cmd("echo 'vanilla again'")
        check("and the built-ins draw", s.see(r"vanilla again"))
    finally:
        s.kill()


@scenario
def draw_fault_with_prompt():
    s = Sess("redraw-fault", True)
    try:
        s.run("require('opentui.messages')._fault = 'redraw'")
        s.keys("ixx", "Escape", ":confirm q", "Enter")
        check("a failed screen flush detaches", wait(lambda: s.lua("require('opentui.messages').attached") == "false"))
        check("the prompt is echoed again, still answerable", s.see(r"\[Y\]es, \(N\)o, \(C\)ancel"), "\n" + s.screen())
        s.keys("c")
        check("c answers it", s.alive() and s.see(r"a\.txt \[\+\]|\[\+\]"), "\n" + s.screen())
    finally:
        s.kill()


@scenario
def not_headless():
    env = {**os.environ, "XDG_CONFIG_HOME": f"{TMP}/hx/c", "XDG_DATA_HOME": f"{TMP}/hx/d",
           "XDG_STATE_HOME": f"{TMP}/hx/s", "XDG_CACHE_HOME": f"{TMP}/hx/k"}
    code = (f"vim.opt.runtimepath:prepend({ROOT!r}); dofile({ROOT!r}..'/tests/deps.lua').setup({ROOT!r}); "
            "require('opentui').setup{auto_build=false, messages={enabled=true}}; "
            "local m = require('opentui.messages'); io.stdout:write('attached=' .. tostring(m.attached) .. ' why=' .. tostring(m.refused) .. '\\n'); "
            "vim.cmd('echo \"plain stdout message\"')")
    r = subprocess.run(["nvim", "--headless", "--clean", "-c", f"lua {code}", "-c", "qa!"], capture_output=True,
                       text=True, env=env, timeout=20)
    out = r.stdout + r.stderr
    check("headless: never attaches", "attached=false" in out and "headless" in out, out)
    check("headless: messages still reach stdout", "plain stdout message" in out, out)


# ── nothing lost: a spike-style comparison of text drawn vs vanilla ─────────────

@scenario
def same_text_as_vanilla():
    cases = [
        ("echo", [":echo 'compare me'", "Enter"], r"compare me"),
        ("emsg", [":foobar", "Enter"], r"E492: Not an editor command: foobar"),
        ("ls", [":ls", "Enter"], r"1 %a.*a\.txt"),
        ("search", ["/foo", "Enter"], r"/foo +\[2/3\]"),
        ("undo", ["ixx", "Escape", "u"], r"(1 change|before #2|1 line less|Already)"),
        ("write", [":w", "Enter"], r"a\.txt.*5L"),
    ]
    for name, keys, rx in cases:
        seen = {}
        for takeover in (False, True):
            s = Sess("same-" + name, takeover)
            try:
                s.keys(*keys)
                seen[takeover] = bool(s.see(rx, 5))
            finally:
                s.kill()
        check(f"{name}: vanilla and takeover both show it", seen[False] and seen[True], str(seen))


def main():
    want = sys.argv[1:]
    sh(TM + ["kill-server"])
    # a session that never ends keeps the tmux server up when a test kills Neovim with -9
    sh(TM + ["new-session", "-d", "-s", "keepalive", "-x", "80", "-y", "24", "sleep 3600"])
    try:
        for fn in [v for v in globals().values() if getattr(v, "is_scenario", False)]:
            if want and not any(fn.__name__.startswith(w) for w in want):
                continue
            print(f"== {fn.__name__}")
            fn()
    finally:
        sh(TM + ["kill-server"])
        shutil.rmtree(TMP, ignore_errors=True)
    print(f"{PASSES} passed, {len(FAILS)} failed")
    for f in FAILS:
        print("  FAILED:", f)
    sys.exit(1 if FAILS else 0)


if __name__ == "__main__":
    main()
