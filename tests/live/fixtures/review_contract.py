"""Independent consumer probes; run via ui_contract_e.sh in an isolated tmux."""
import json
import os
import re
import subprocess
import sys
import time
import unittest
from pathlib import Path

ROOT = Path(os.environ["REVIEW_ROOT"])
sys.path.insert(0, str(ROOT / "tests/live"))
from cells import check, parse


def cmd(*args):
    return subprocess.check_output(args, text=True, timeout=10).rstrip("\n")


def tmux(*args):
    return cmd("tmux", "-L", os.environ["SMOKE_SOCK"], *args)


def lua(source):
    expr = "luaeval('" + ("(function() " + source + " end)()").replace("'", "''") + "')"
    return cmd("nvim", "--server", os.environ["LIVE_TMP"] + "/sock", "--remote-expr", expr)


def press(*keys):
    tmux("send-keys", *keys)
    time.sleep(.22)


def screen():
    frame = tmux("capture-pane", "-p")
    assert not re.search(r"\bE\d+:|-- INSERT --", frame), frame
    return frame


def until(get, pred):
    end = time.monotonic() + 4
    while True:
        value = get()
        if pred(value):
            return value
        if time.monotonic() > end:
            raise AssertionError(f"condition not met; last observation:\n{value}")
        time.sleep(.06)


def see(text):
    return until(screen, lambda f: text in f)


def footer():
    return " ".join(line for line in screen().splitlines() if "╰" in line)


def rows():
    return "{{id='a',label='mint one'},{id='b',label='ochre'},{id='c',label='mint two'}}"


class Host(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        src = lua("return debug.getinfo(require('opentui.ui').list,'S').source")
        assert Path(src.lstrip("@")).resolve().is_relative_to(ROOT.resolve()), src

    def setUp(self):
        lua("ui=require('opentui.ui'); events={}; picked=''; return 1")

    def tearDown(self):
        lua("if h and h:is_open() then h:close() end; return 1")
        time.sleep(.25)

    def open(self, kind, spec, marker):
        lua(f"h=ui.{kind}{{id='review',title='Review', width=170, height=22, {spec}}}; return 1")
        see(marker)

    def app(self, widget, marker):
        entry = json.dumps(str(ROOT / "tests/live/fixtures/review_app.tsx"))
        self.open("app", f"entry={entry},args={{widget='{widget}'}},handlers={{}}", marker)

    def test_mdview_keys_links_history_and_contrast(self):
        for theme in ("catppuccin", "ashes", "one_light"):
            with self.subTest(theme=theme):
                lua(f"require('nvconfig').base46.theme='{theme}'; require('base46').load_all_highlights(); return 1")
                self.app("md", "Contents")
                try:
                    leg = footer()
                    self.assertIn("⇥/⇧⇥ link", leg)
                    self.assertIn("i index", leg)
                    self.assertNotIn("H back", leg)
                    self.assertNotIn("L forward", leg)
                    bg = lua("return require('opentui.theme').resolve().tokens.bg")
                    cols = tmux("capture-pane", "-p", "-e")
                    # cells.check recognizes close/cancel footers; the app says quit.
                    colors = check(cols.replace("quit", "close"), bytes.fromhex(bg[1:]))
                    print(theme, " ".join(f"{k}={v[0]:.2f}" for k, v in colors.items()))
                    for role, (ratio, at) in colors.items():
                        self.assertIsNotNone(at, f"missing {role} samples")
                        self.assertGreaterEqual(ratio, 4.5, (theme, role, at))
                    press("H", "L")
                    see("Contents")
                    self.assertNotIn("L forward", footer())
                    press("Tab", "Tab", "BTab")
                    self.assertIn("⏎ follow", footer())
                    press("Enter")
                    see("Destination north.md")
                    self.assertIn("H back", footer())
                    self.assertNotIn("L forward", footer())
                    self.assertNotIn("follow", footer())
                    self.assertNotIn("⇥/⇧⇥", footer())
                    press("L", "Tab", "BTab", "Enter")
                    see("Destination north.md")
                    press("H")
                    see("Contents")
                    self.assertIn("L forward", footer())
                    self.assertNotIn("H back", footer())
                    press("L")
                    see("Destination north.md")
                    press("i")
                    see("Contents")
                finally:
                    lua("h:close(); return 1")
                    time.sleep(.3)

    def test_enter_advertised_only_if_effective(self):
        self.app("md", "Contents")
        advertised = "⏎ follow" in footer()
        press("Enter")
        self.assertEqual(advertised, "Destination" in screen())

    def test_mdview_unbound_alt_count(self):
        self.app("long", "Paragraph 1.")
        press("5", "j")
        def paragraphs():
            return re.findall(r"Paragraph \d+\.", screen())
        five = paragraphs()
        press("g", "g")
        self.assertNotEqual(five, paragraphs())
        press("5", "M-j", "j")
        self.assertEqual(five, paragraphs(), "unbound Alt-j consumed the pending count")

    def test_table_unlisted_reverse(self):
        self.open("table", "columns={{id='c',title='Colour'}},rows={{id='a',cells={c='Amber'}},"
                  "{id='v',cells={c='Verdigris'}}}", "Verdigris")
        try:
            tmux("resize-window", "-x", "48", "-y", "42")
            until(screen, lambda f: len(max(f.splitlines(), key=len)) <= 48 and "Verdigris" in f)
            # Expected behaviour (lead decision, rule 07 / legendDropOrder): at a narrow width the
            # legend may drop lower-priority entries such as `S reverse`; the key stays active.
            # So this does not require the footer to advertise S, only that S works.
            press("S")
            frame = screen()
            self.assertLess(frame.index("Verdigris"), frame.index("Amber"), "S must reverse the order whether or not the footer lists it")
        finally:
            tmux("resize-window", "-x", "190", "-y", "42")

    def test_app_tree(self):
        self.app("tree", "Copper root")
        press("l")
        see("Copper leaf")
        press("h")
        self.assertNotIn("Copper leaf", screen())

    def test_app_section_list(self):
        self.app("list", "Copper leaf")
        self.assertIn("Copper section", screen())
        press("Enter")
        self.assertNotIn("Copper leaf", screen())

    def list_spec(self, extra):
        return (f"sections={{{{id='s',title='Pigments',rows={rows()}}}}},start='a',"
                "on_select=function(r) picked=r.id end," + extra)

    def test_filter(self):
        self.open("list", self.list_spec("search='filter'"), "ochre")
        press("/", "mint")
        see("2 of 3")
        self.assertNotIn("ochre", screen())
        press("Enter")
        see("2 of 3")
        self.assertNotIn("n/N", footer())
        press("n", "Enter")
        first = lua("return picked")
        self.assertIn(first, ("a", "c"))
        for k in ("n", "N"):
            press(k, "Enter")
            self.assertEqual(first, lua("return picked"))
        press("Escape")
        see("ochre")

    def test_filter_keeps_state_on_aborted_edit(self):
        self.open("list", self.list_spec("search='filter'"), "ochre")
        press("/", "mint", "Enter")
        see("2 of 3")
        press("/", "zz")
        self.assertNotIn("mint one", until(screen, lambda f: "no match" in f or "0 of 3" in f))
        press("Escape")
        frame = see("2 of 3")
        self.assertNotIn("ochre", frame)
        press("Escape")
        see("ochre")

    def test_jump(self):
        self.open("list", self.list_spec("search=true"), "ochre")
        press("/", "mint", "Enter")
        see("ochre")
        press("Enter")
        first = lua("return picked")
        press("n", "Enter")
        self.assertEqual({first, lua("return picked")}, {"a", "c"})
        press("N", "Enter")
        self.assertEqual(first, lua("return picked"))

    def test_danger_marks(self):
        keys = ("keys={{key='D',action='many',desc='many',danger=true},"
                "{key='X',action='single',desc='single',danger=true,marks=false}},"
                "multi=true,on_action=function(act,ctx) table.insert(events,act) end")
        self.open("list", self.list_spec(keys), "ochre")
        lua("h:mark({'c','a'}); return 1")
        press("j", "D")
        def dialog():
            return lua("return table.concat(vim.api.nvim_buf_get_lines(0,0,-1,false),'\\n')")
        see("2 marked rows:")
        frame = until(dialog, lambda text: "2 marked rows:" in text)
        for name in ("mint one", "mint two"):
            self.assertIn(name, frame)
        press("n")
        self.assertEqual("0", lua("return #events"))
        press("X")
        frame = until(dialog, lambda text: "ochre" in text and "mint one" not in text)
        self.assertNotIn("mint two", frame)
        self.assertNotIn("marked rows:", frame)
        press("y")
        until(lambda: lua("return table.concat(events,',')"), lambda a: a == "single")

    def test_danger_names_ninth_hidden_row(self):
        lua("r={}; ids={}; for i=1,9 do ids[i]='id'..i;"
            "r[i]={id=ids[i],label='Hidden pigment '..i} end; return 1")
        self.open("list", "sections={{id='s',title='Visible',rows={{id='a',label='Water'}}},"
                  "{id='t',title='Reserve',collapsed=true,rows=r}},start='a',multi=true,"
                  "keys={{key='D',desc='discard',action='discard',danger=true}},"
                  "on_action=function() table.insert(events,'discard') end", "Water")
        self.assertNotIn("Hidden pigment", screen())
        lua("h:mark(ids); return 1")
        press("D")
        try:
            frame = see("9 marked rows:")
            for i in range(1, 10):
                self.assertIn(f"Hidden pigment {i}", frame)
        finally:
            press("n")
        self.assertEqual("0", lua("return #events"))

    def test_table(self):
        spec = """columns={{id='c',title='Colour',fill=true},{id='k',title='Kind'}},
          intro={'Swatches'},multi=true,on_marks=function(m,ctx)
            table.insert(events,table.concat(m,',')..':'..table.concat(ctx.marked,',')) end,
          rows={{id='a',cells={c='Amber',k='Tint'},expanded=true,
            children={{id='b',cells={c='Bronze',k='Oxide'},cell_hl={k='danger'}}}},
            {id='v',cells={c='Verdigris'}}}"""
        self.open("table", spec, "Oxide")
        self.assertIn("Swatches", screen())
        self.assertIn("S reverse", footer())
        data = parse(tmux("capture-pane", "-p", "-e"))
        line = next(c for c in data if "Oxide" in "".join(i[0] for i in c))
        text = "".join(i[0] for i in line)
        self.assertNotEqual(line[text.index("Bronze")][1], line[text.index("Oxide")][1])
        press("Tab")
        self.assertNotIn("Bronze", screen())
        press("Tab", "S")
        frame = see("Bronze")
        self.assertLess(frame.index("Verdigris"), frame.index("Amber"))
        self.assertLess(frame.index("Amber"), frame.index("Bronze"))
        lua("h:select('b'); return 1")
        press("Space")
        until(lambda: lua("return table.concat(h:marks(),',')"), lambda v: v == "b")
        self.assertEqual("b:b", lua("return events[#events]"))
        self.assertEqual("b", lua("h:marks()[1]='tampered'; return h:marks()[1]"))
        lua("h:update({rows={},empty='No swatches',intro=false}); return 1")
        self.assertNotIn("Swatches", see("No swatches"))

    def test_tab_marks_remain_separate(self):
        tab = ("{{id='a',title='Paint',spec={multi=true,rows=" + rows() + "}},"
               "{id='b',title='Ink',spec={multi=true,rows={{id='black',label='Black ink'}}}}}")
        self.open("tabs", "tabs=" + tab, "mint one")
        press("Space")
        self.assertEqual("a", lua("return table.concat(h:marks(),',')"))
        press("2")
        see("Black ink")
        until(lambda: lua("return table.concat(h:marks(),',')"), lambda ids: ids == "")
        press("Space")
        self.assertEqual("black", lua("return table.concat(h:marks(),',')"))
        press("1")
        see("mint one")
        self.assertEqual("a", lua("return table.concat(h:marks(),',')"))

    def test_tree_empty_patch(self):
        self.open("tree", "rows={},empty='No trees'", "No trees")
        lua("h:update({empty='No groves'}); return 1")
        self.assertNotIn("No trees", see("No groves"))

    def test_hide_count(self):
        self.open("list", f"sections={{{{id='a',title='Opaque',hide_count=true,rows={rows()}}},"
                  "{id='b',title='Clear',rows={{id='d',label='Water'}}}}", "Water")
        self.assertIn("Opaque", screen())
        self.assertNotRegex(screen(), r"Opaque\s*\(\d+\)")
        self.assertRegex(screen(), r"Clear\s*\(1\)")

    def test_free_and_alt(self):
        self.open("list", self.list_spec(
            "free_keys={'p','g'},keys={{key='p',desc='put',action='put'},"
            "{key='g',desc='get',action='get'},{key='<A-x>',desc='swap',action='swap'}},"
            "preview={on_preview=function(r,cb) cb('Pigment preview') end},"
            "on_action=function(a) table.insert(events,a) end"), "Pigment preview")
        for label in ("g get", "p put", "A-x swap"):
            self.assertIn(label, footer())
        self.assertNotIn("gg/G", footer())
        press("p", "g", "M-x")
        self.assertEqual("put,get,swap", lua("return table.concat(events,',')"))
        self.assertIn("Pigment preview", screen())

    def test_unbound_alt_count(self):
        lua("r={}; for i=1,9 do r[i]={id=tostring(i),label='Paint '..i} end; return 1")
        self.open("tree", "rows=r,on_select=function(row) picked=row.id end", "Paint 1")
        press("5", "j", "Enter")
        self.assertEqual("6", lua("return picked"))
        press("g", "g", "5", "M-j", "j", "Enter")
        # Rule 07: an unbound key does not change the pending motion.
        self.assertEqual("6", lua("return picked"), "unbound Alt-j consumed the pending count")

    def test_preview(self):
        self.open("tree", f"rows={rows()},preview={{position='right',on_preview=function(r,cb)"
                  " if r.id=='a' then cb({markdown='# Vermilion\\n\\n**Brilliant**'}) "
                  "else cb({styled={{{'Cobalt','danger'},{' stone','ok'}}}}) end end}", "Brilliant")
        self.assertIn("Vermilion", screen())
        self.assertNotIn("**Brilliant**", screen())
        press("j")
        see("Cobalt stone")
        cells = next(r for r in parse(tmux("capture-pane", "-p", "-e"))
                     if "Cobalt stone" in "".join(c[0] for c in r))
        pos = "".join(c[0] for c in cells).index("Cobalt stone")
        self.assertNotEqual(cells[pos][1], cells[pos + 7][1])

    def test_body_first(self):
        name = "B" * 80
        spec = ("columns={{id='c',title='Body',width=80}},rows={{id='a',cells={c='"
                + name + "'}}},preview={position='right',body_first=true,on_preview=function(_,cb) cb('ProofPane') end}")
        self.open("table", spec, "ProofPane")
        try:
            tmux("resize-window", "-x", "105", "-y", "42")
            # wait for the redrawn body, not just the pane gone: a blank frame mid-redraw has neither
            frame = until(screen, lambda f: name in f and "ProofPane" not in f)
            self.assertIn(name, frame)
            until(footer, lambda leg: "q close" in leg and "C-f" not in leg)
        finally:
            tmux("resize-window", "-x", "190", "-y", "42")
        see("ProofPane")

    def test_tabs(self):
        self.open("tabs", "tabs={{id='a',title='Atlas',spec={rows={{id='x',label='Island'}}}}}", "Island")
        lua("h:add_tab({id='b',title='Inset',select=true,spec={rows={{id='y',label='Bay'}}}});return 1")
        self.assertIn("Inset", see("Bay"))
        lua("h:remove_tab('b');return 1")
        self.assertNotIn("Inset", see("Island"))
        lua("pcall(h.remove_tab,h,'a');return 1")
        see("Island")

    def test_notice_reentry(self):
        self.open("tree", f"rows={rows()},on_select=function(r) picked=r.id end", "ochre")
        lua("ui.notice('Pigment saved',{wait=true,on_close=function() h:focus() end});return 1")
        see("Pigment saved")
        press("Enter")
        until(lambda: lua("return vim.api.nvim_get_mode().mode"), lambda mode: mode == "t")
        press("j", "Enter")
        self.assertEqual("b", lua("return picked"))


if __name__ == "__main__":
    unittest.main(verbosity=2)
