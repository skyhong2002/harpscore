"""Tests for the HarpScore Jianpu plugin core and its batch/verify tool.

The planning rules live in plugins/HarpScore/jianpu-core.js so the MuseScore
plugin and these tests run the same code. Node evaluates it; the tests are
skipped when no working Node is available. MuseScore itself is not needed.
"""
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import unittest
import zipfile
import xml.etree.ElementTree as ET
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
CORE = ROOT / "plugins" / "HarpScore" / "jianpu-core.js"
sys.path.insert(0, str(ROOT / "tools"))
import harpscore_jianpu as tool  # noqa: E402


def find_node():
    for c in [os.environ.get("NODE"), shutil.which("node"),
              *sorted(str(p) for p in Path.home().glob(".nvm/versions/node/*/bin/node"))]:
        if not c:
            continue
        try:
            subprocess.run([c, "--version"], check=True, capture_output=True, timeout=20)
            return c
        except (OSError, subprocess.SubprocessError):
            continue
    return None


NODE = find_node()

RUNNER = r"""
const fs = require('fs'), vm = require('vm');
const ctx = {}; vm.createContext(ctx);
vm.runInContext(fs.readFileSync(process.argv[1], 'utf8'), ctx);
const input = JSON.parse(fs.readFileSync(0, 'utf8'));
const out = input.map(c => c.fn === 'role' ? ctx.roleForPart(c.id, c.names)
  : c.fn === 'staff' ? ctx.planStaffMeasure(c.measure, c.role, ctx.DEFAULT_PROFILE)
  : c.fn === 'stretch' ? ctx.measureStretchPlan(c.bars, c.print)
  : c.fn === 'rows' ? ctx.layoutRows(c.ends, c.moves, c.sizes)
  : c.fn === 'chordText' ? ctx.chordSymbolText(c.text)
  : c.fn === 'chordMarkup' ? ctx.chordSymbolMarkup(ctx.chordSymbolText(c.text))
  : ctx.planMeasure(c.measure, c.role, ctx.DEFAULT_PROFILE));
process.stdout.write(JSON.stringify(out));
"""


def run_core(cases):
    proc = subprocess.run([NODE, "-e", RUNNER, str(CORE)], input=json.dumps(cases),
                          capture_output=True, text=True, timeout=60, check=True)
    return json.loads(proc.stdout)


TPC = {"C": 14, "D": 16, "E": 18, "F": 13, "G": 15, "A": 17, "B": 19}
TYPES = {1920: "whole", 960: "half", 480: "quarter", 240: "eighth", 120: "16th"}


def ev(tick, dur, note=None, dots=0, tie_in=False, velocity=None, chord=None, rest=False,
       nominal=None, tied=None):
    nominal = nominal or dur
    base = round(nominal / (2 - 0.5 ** dots))
    notes = []
    for n in ([note] if note else []) + (chord or []):
        step, alter, octave = n[0], n.count("#") - n.count("b"), int(n[-1])
        notes.append({"pitch": 12 * (octave + 1) + "C D EF G A B".index(step) + alter,
                      "tpc": TPC[step] + 7 * alter, "tieIn": tie_in if tied is None else n in tied})
    return {"tick": tick, "dur": dur, "nominal": nominal, "type": TYPES[base], "dots": dots,
            "rest": rest or not notes, "tuplet": False, "notes": notes, "tieIn": tie_in,
            "tieOut": False, "velocity": velocity}


def measure(events, num=4, den=4):
    return {"len": num * 1920 // den, "num": num, "den": den, "events": events}


def texts(plan, kind=None):
    return [(i["tick"], i["text"]) for i in plan["items"] if kind is None or i["kind"] == kind]


@unittest.skipUnless(NODE, "no working Node.js")
class CoreRules(unittest.TestCase):
    def plan(self, events, role="melody", **sig):
        return run_core([{"measure": measure(events, **sig), "role": role}])[0]

    def test_boundary_moves_change_only_the_two_adjacent_rows(self):
        ends = [3, 7, 11, 15, 18, 20]
        cases = [{"fn": "rows", "ends": ends, "moves": moves, "sizes": [1, 2]}
                 for moves in ([[2, 1]], [[2, -1]], [[2, 1], [2, -1]])]
        plus, minus, restored = run_core(cases)
        self.assertEqual(plus, {"ends": [3, 8, 11, 15, 18, 20], "pages": [1, 3, 5]})
        self.assertEqual(minus["ends"], [3, 6, 11, 15, 18, 20])
        self.assertEqual(restored["ends"], ends)

    def test_reject_empty_rows_last_boundary_and_invalid_page_sizes(self):
        for move, sizes in [([1, -1], []), ([2, 1], []), ([1, 1], [0])]:
            with self.assertRaises(subprocess.CalledProcessError):
                run_core([{"fn": "rows", "ends": [0, 3], "moves": [move], "sizes": sizes}])

    def test_print_density_respects_shared_columns_and_manual_stretch(self):
        bars = [{"width": width, "ink": ink, "stretch": 1.2}
                for width, ink in [(26.6, 19.3), (26.5, 19.3), (27.4, 21.9), (32, 15.7)]]
        first, second, dense, sparse = run_core([{"fn": "stretch", "bars": bars, "print": True}])[0]
        self.assertAlmostEqual(first, second, delta=0.01)
        self.assertGreater(dense, first)
        self.assertLess(sparse, 1.2)
        self.assertGreaterEqual(sparse, 1.2 * 0.55)

    def test_sparse_measure_gives_space_to_the_dense_measure(self):
        bars = [
            {"width": 36, "ink": 11, "stretch": 1},
            {"width": 28, "ink": 25, "stretch": 1},
            {"width": 36, "ink": 22, "stretch": 1},
        ]
        sparse, dense, adequate = run_core([{"fn": "stretch", "bars": bars}])[0]
        self.assertLess(sparse, 1)
        self.assertGreater(dense, 1)
        self.assertEqual(adequate, 1)

    def test_stretch_preserves_a_balanced_row_or_row_with_no_room_to_give(self):
        cases = [
            [{"width": 20, "ink": 10, "stretch": 0.8}, {"width": 40, "ink": 20, "stretch": 1.2}],
            [{"width": 20, "ink": 21, "stretch": 0.8}, {"width": 22, "ink": 32, "stretch": 1.2}],
            [{"width": 42, "ink": 12, "stretch": 0.8}],
        ]
        self.assertEqual(run_core([{"fn": "stretch", "bars": bars} for bars in cases]),
                         [[0.8, 1.2], [0.8, 1.2], [0.8]])

    def test_fixed_c_octaves_follow_sounding_pitch(self):
        # J01/J01a: chromatic C5 is the unpointed 1; C6 has one dot above,
        # B4 one dot below; bass uses C3.
        p = self.plan([ev(0, 480, "C5"), ev(480, 480, "C6"), ev(960, 480, "B4"), ev(1440, 480, "G6")])
        dots = [(i["tick"], round(i["y"], 2)) for i in p["items"] if i["kind"] == "octaveDot"]
        self.assertEqual(dots, [(480, -1.3), (960, 1.6), (1440, -1.3)])
        bass = self.plan([ev(0, 960, "C3"), ev(960, 960, "G2")], role="bass")
        self.assertEqual([t for t, _ in texts(bass, "octaveDot")], [960])

    def test_accidentals_reset_by_measure_and_octave(self):
        # J02: rewrite only when the alteration changes; naturals when restored.
        p = self.plan([ev(0, 480, "F#5"), ev(480, 480, "F#5"), ev(960, 480, "F5"), ev(1440, 480, "F#4")])
        self.assertEqual(texts(p, "accidental"), [(0, "♯"), (960, "♮"), (1440, "♯")])

    def test_long_notes_dashes_and_dotted_values(self):
        # J06/J07: one dash per quarter; the dot sits at the undotted end.
        p = self.plan([ev(0, 1440, "E5", dots=1), ev(1440, 480, "D5")])
        self.assertEqual(texts(p, "dash"), [(480, "–"), (960, "–")])
        q = self.plan([ev(0, 720, "C5", dots=1), ev(720, 240, "D5"), ev(960, 960, None)])
        self.assertEqual(texts(q, "durationDot"), [(480, "·")])
        self.assertEqual(texts(q, "rest"), [(960, "0"), (1440, "0")])

    def test_tied_remainders_become_dots_and_half_bar_restates(self):
        # J07: quarter tied to an eighth reads as a dotted quarter.
        p = self.plan([ev(0, 480, "C5"), ev(480, 240, "C5", tie_in=True), ev(720, 240, "D5"),
                       ev(960, 960, "E5")])
        self.assertIn((480, "\u00B7"), texts(p, "durationDot"))
        self.assertNotIn((480, "1"), texts(p, "digit"))
        self.assertEqual([(l["start"], l["end"]) for l in p["lines"]], [(720, 721)])
        # After a short syncopated note the tied beat restates its digit.
        q = self.plan([ev(0, 360, "A5", dots=1), ev(360, 120, "F#5"), ev(480, 240, "F#5", tie_in=True),
                       ev(720, 240, "D5"), ev(960, 960, "D5")])
        self.assertIn((480, "4"), texts(q, "digit"))
        self.assertNotIn((480, "\u00B7"), texts(q, "durationDot"))
        # 2/2: the half bar is a beat; a tied eighth there restates the digit.
        cut = self.plan([ev(0, 960, "C5"), ev(960, 240, "C5", tie_in=True), ev(1200, 720, None, dots=1)],
                        num=2, den=2)
        self.assertIn((960, "1"), texts(cut, "digit"))
        # J04: in 4/4 a tie into beat 3 restates the digit, without accidental.
        h = self.plan([ev(0, 960, "F#5"), ev(960, 960, "F#5", tie_in=True)])
        self.assertEqual(texts(h, "digit"), [(0, "4"), (960, "4")])
        self.assertEqual(texts(h, "accidental"), [(0, "\u266F")])

    def test_octave_dyads_use_one_digit(self):
        # J20: the lower note's digit; the plugin draws the ⑧ range line.
        p = self.plan([ev(0, 480, "G4", chord=["G5"]), ev(480, 480, "C5", chord=["E5"])])
        self.assertEqual(texts(p, "digit")[0], (0, "5"))
        self.assertEqual(sum(1 for t in texts(p, "digit") if t[0] == 0), 1)
        self.assertEqual(sum(1 for t in texts(p, "digit") if t[0] == 480), 2)

    def test_chord_x_without_velocity_unless_accented(self):
        e1 = ev(0, 480, "C4", chord=["E4"]); e2 = ev(480, 480, "C4", chord=["E4"]); e2["accent"] = True
        p = self.plan([e1, e2], role="chord")
        self.assertEqual(texts(p, "rhythm"), [(0, "x"), (480, "X")])

    def test_tied_continuation_on_beat_is_a_dash_but_not_at_bar_start(self):
        p = self.plan([ev(0, 480, "G5", tie_in=True), ev(480, 480, "G5", tie_in=True)])
        self.assertEqual(texts(p)[:2], [(0, "5"), (480, "–")])

    def test_tuplets_and_double_dots_place_symbols_in_real_time(self):
        # Dotted-eighth triplet: written 360, sounding 240 -> dot after 160.
        p = self.plan([ev(0, 240, "C5", dots=1, nominal=360), ev(240, 80, "D5", nominal=120)])
        self.assertEqual(texts(p, "durationDot"), [(160, "\u00B7")])
        # Half-note triplet: written 960, sounding 640 -> dash after 320.
        h = self.plan([ev(0, 640, "C5", nominal=960)])
        self.assertEqual(texts(h, "dash"), [(320, "\u2013")])
        # Double-dotted quarter: two dots; double-dotted half: dashes then a dot.
        q = self.plan([ev(0, 840, "C5", dots=2), ev(840, 120, "D5")])
        self.assertEqual(texts(q, "durationDot"), [(480, "\u00B7"), (720, "\u00B7")])
        w = self.plan([ev(0, 1680, "C5", dots=2), ev(1680, 240, "D5")])
        self.assertEqual(texts(w, "dash"), [(480, "\u2013"), (960, "\u2013")])
        self.assertEqual(texts(w, "durationDot"), [(1440, "\u00B7")])

    def test_partial_tie_in_a_stack_keeps_the_new_attack(self):
        p = self.plan([ev(0, 480, "D5"), ev(480, 480, "C5", chord=["E5"], tie_in=True, tied=["C5"])])
        self.assertEqual([t for t in texts(p) if t[0] == 480], [(480, "\u2013"), (480, "3")])

    def test_underlines_break_per_beat(self):
        # J04/J05: eighths in 4/4 group by quarter; 16ths add a second level.
        p = self.plan([ev(0, 240, "C5"), ev(240, 240, "D5"), ev(480, 120, "E5"),
                       ev(600, 120, "F5"), ev(720, 240, "G5"), ev(960, 960, "A5")])
        spans = sorted((l["start"], l["end"], l["level"]) for l in p["lines"])
        self.assertEqual(spans, [(0, 240, 1), (480, 600, 2), (480, 720, 1)])

    def test_leading_eighth_rest_is_not_underlined(self):
        # J18: 0 plus three eighths starts the line at the first sound.
        p = self.plan([ev(0, 240, None), ev(240, 240, "C5"), ev(480, 240, "D5"), ev(720, 240, "E5")],
                      num=2, den=2)
        self.assertEqual([(l["start"], l["end"]) for l in p["lines"]], [(240, 720)])

    def test_compound_meter_groups_by_dotted_quarter(self):
        p = self.plan([ev(0, 240, "C5"), ev(240, 240, "D5"), ev(480, 240, "E5"),
                       ev(720, 240, "F5"), ev(960, 240, "G5"), ev(1200, 240, "A5")], num=6, den=8)
        self.assertEqual(sorted((l["start"], l["end"]) for l in p["lines"]), [(0, 480), (720, 1200)])

    def test_stacked_melody_and_chord_rhythm(self):
        # J16: two pitches stack small digits around the single-note centre.
        p = self.plan([ev(0, 1920, "C5", chord=["E5"])])
        digits = [(i["text"], i["y"], i["size"]) for i in p["items"] if i["kind"] == "digit"]
        self.assertEqual(digits, [("1", 1.15, 9), ("3", -1.15, 9)])
        # J09: chord harmonica prints x/X by the profile's velocity threshold.
        c = self.plan([ev(0, 480, "C4", velocity=40, chord=["E4"]), ev(480, 480, "C4", velocity=80)], role="chord")
        # Uniform strong velocity is the ordinary attack: all x.
        m = measure([ev(0, 480, "C4", velocity=96), ev(480, 480, "C4", velocity=96)])
        m["weakestVelocity"] = 96
        u = run_core([{"measure": m, "role": "chord"}])[0]
        self.assertEqual(texts(u, "rhythm"), [(0, "x"), (480, "x")])
        # A part that marks accents: only accented attacks are X.
        a1 = ev(0, 480, "C4", velocity=115); a2 = ev(480, 480, "C4", velocity=96); a2["accent"] = True
        am = measure([a1, a2]); am["weakestVelocity"] = 64; am["accentMode"] = True
        acc = run_core([{"measure": am, "role": "chord"}])[0]
        self.assertEqual(texts(acc, "rhythm"), [(0, "x"), (480, "X")])
        self.assertEqual(texts(c, "rhythm"), [(0, "x"), (480, "X")])

    def test_stacked_octave_dots_clear_digits_and_underlines(self):
        # J16/J08b: an eighth-note dyad A4/F4 under C5 = 1: the upper 6's low
        # dot sits in the gap between the digits, the lower 4's low dot below
        # the stack's underline; two dots in the gap open the stack.
        p = self.plan([ev(0, 240, "F4", chord=["A4"]), ev(240, 240, None), ev(480, 960, "C5")])
        dots = sorted(i["y"] for i in p["items"] if i["kind"] == "octaveDot")
        line = [l["y"] for l in p["lines"]][0]
        self.assertAlmostEqual(dots[0], -1.15 + 1.28)
        self.assertGreater(dots[1], line + 0.5)
        q = self.plan([ev(0, 1920, "F2", chord=["A2"])])
        digits = sorted(i["y"] for i in q["items"] if i["kind"] == "digit")
        self.assertAlmostEqual(digits[0], -1.15 - 2 * 0.36)  # three dots in the gap

    def test_four_note_stack_stays_compact(self):
        # A chord on one harmonica: four digits at 0.6 around the centre.
        p = self.plan([ev(0, 1920, "G5", chord=["C6", "E6", "G6"])])
        digits = sorted(i["y"] for i in p["items"] if i["kind"] == "digit")
        self.assertEqual(len(digits), 4)
        self.assertAlmostEqual(digits[0] + digits[-1], 0, places=6)
        self.assertLessEqual(digits[-1] - digits[0], 3 * 1.55 + 1e-6)
        self.assertTrue(all(i["size"] == 12 * 0.6 for i in p["items"] if i["kind"] == "digit"))

    def test_chord_symbol_text_uses_real_accidentals(self):
        cases = {"G7": "G7", "F#dim7": "F\u266F\u00B07", "Bbm": "B\u266Dm", "C7b9": "C7\u266D9",
                 "Dsus4": "Dsus4", "<sym>x</sym>": "x", "": ""}
        got = run_core([{"fn": "chordText", "text": t} for t in cases])
        self.assertEqual(got, list(cases.values()))

    def test_chord_accidentals_use_the_compact_face(self):
        cases = ["B b m", "F # dim7", "D/F #", "G7"]
        got = run_core([{"fn": "chordMarkup", "text": text} for text in cases])
        flat = '<font face="FreeSans"/>♭<font face="Avenir Next"/>'
        sharp = '<font face="FreeSans"/>♯<font face="Avenir Next"/>'
        letters = '<font face="Avenir Next"/>'
        self.assertEqual(got, [f"{letters}B{flat}m", f"{letters}F{sharp}°7", f"{letters}D/F{sharp}", "G7"])

    def test_all_voices_are_numbered(self):
        # Same rhythm in two voices: one stack of digits per attack.
        m = measure([ev(0, 1920, "G5")]); m["voices"] = [m["events"], [ev(0, 1920, "D5")]]
        merged = run_core([{"fn": "staff", "measure": m, "role": "melody"}])[0]
        self.assertEqual(merged["mode"], "merged")
        self.assertEqual(sorted(t for _, t in texts(merged, "digit")), ["2", "5"])
        # Different rhythms: two rows, voice 1 above voice 2, each with lines.
        v1 = [ev(0, 480, None), ev(480, 960, "G5"), ev(1440, 240, "A5"), ev(1680, 240, "B5")]
        v2 = [ev(0, 1920, "D5")]
        r = measure(v1); r["voices"] = [v1, v2]
        rows = run_core([{"fn": "staff", "measure": r, "role": "melody"}])[0]
        self.assertEqual(rows["mode"], "rows")
        ys = {i["text"]: i["y"] for i in rows["items"] if i["kind"] == "digit"}
        self.assertLess(ys["5"], 0)
        self.assertGreater(ys["2"], 0)
        self.assertTrue(rows["lines"])

    def test_roles_from_instrument_and_names(self):
        cases = [("harmonica-c16c", ["Chromatic H. 1"], "melody"), ("melodica", ["Chromatic H. II"], "melody"),
                 ("harmonica", ["D. Bass H."], "bass"), ("harmonica-c16c", ["1st."], "melody"),
                 ("harmonica", ["Part I"], "melody"), ("harmonica-c16c", ["Chromonica I"], "melody"),
                 ("flute", ["C H. 1"], "melody"), ("flute", ["C H."], "melody"), ("flute", ["Chord H."], "chord"), ("concertina", ["Chord H."], "chord"),
                 ("bass-harmonica", ["DB H."], "bass"), ("piano", ["Piano"], None),
                 ("glass-harmonica", ["Glass Harmonica"], None), ("harmonica-chordet", [], "chord")]
        got = run_core([{"fn": "role", "id": i, "names": n} for i, n, _ in cases])
        self.assertEqual(got, [r for _, _, r in cases])


MSCX = """<museScore version="4.70"><Score>
<Staff id="1"><Measure><voice>
  <Chord><durationType>quarter</durationType><Note><pitch>72</pitch><tpc>14</tpc></Note></Chord>
  <Rest><dots>1</dots><durationType>half</durationType>{restcolor}<NoteDot/></Rest>
</voice>{anchor}</Measure></Staff></Score></museScore>"""


class VerifyTool(unittest.TestCase):
    def write(self, tmp, name, **fmt):
        fmt.setdefault("restcolor", "")
        fmt.setdefault("anchor", "")
        path = Path(tmp) / name
        path.write_text(MSCX.format(**fmt))
        return path

    def test_overlay_only_changes_pass_and_music_changes_fail(self):
        import tempfile
        with tempfile.TemporaryDirectory() as tmp:
            src = self.write(tmp, "a.mscx")
            anchor = ('<voice/><voice/><voice><Rest><color r="0" g="0" b="1" a="255"/>'
                      '<visible>0</visible><durationType>quarter</durationType></Rest></voice>')
            ok = self.write(tmp, "b.mscx", restcolor='<color r="255" g="255" b="255" a="0"/>', anchor=anchor)
            self.assertEqual(tool.verify(src, ok), [])
            text = src.read_text()
            changes = {
                "pitch": text.replace("<pitch>72</pitch>", "<pitch>73</pitch>"),
                "shifted": text.replace("<voice>\n  <Chord>", "<voice><location><fractions>1/8</fractions></location>\n  <Chord>"),
                "muted": text.replace("<tpc>14</tpc>", "<tpc>14</tpc><play>0</play>"),
                "dead": text.replace("<tpc>14</tpc>", "<tpc>14</tpc><head>cross</head><dead>1</dead>"),
                "dynamic": text.replace("<voice>\n", "<voice><Dynamic><subtype>pp</subtype><velocity>33</velocity></Dynamic>\n"),
                "ottava": text.replace("<voice>\n", '<voice><Spanner type="Ottava"><Ottava><subtype>8va</subtype></Ottava>'
                                       '<next><location><fractions>1/4</fractions></location></next></Spanner>\n'),
            }
            for name, changed in changes.items():
                self.assertNotEqual(changed, text, name)
                bad = Path(tmp) / f"{name}.mscx"
                bad.write_text(changed)
                self.assertTrue(tool.verify(src, bad), name)

    def test_rest_dots_hidden_only_on_overlaid_rests(self):
        root = ET.fromstring(MSCX.format(restcolor='<color r="255" g="255" b="255" a="0"/>', anchor=""))
        self.assertEqual(tool.hide_rest_dots(root), 1)
        self.assertEqual(root.find(".//NoteDot/visible").text, "0")
        plain = ET.fromstring(MSCX.format(restcolor="", anchor=""))
        self.assertEqual(tool.hide_rest_dots(plain), 0)


class LayoutNames(unittest.TestCase):
    def test_layout_part_names_follow_d128(self):
        import re
        for path in (ROOT / "layouts" / "summer").glob("*.mscx"):
            text = path.read_text()
            self.assertEqual(set(re.findall(r"<shortName>([^<]*)</shortName>", text)), {""}, path.name)
            for name in re.findall(r"<longName>([^<]*)</longName>", text):
                self.assertRegex(name, r"^(C H\.( \d)?|Chord|DB H\.|Piano)$", path.name)


class NumberedBrackets(unittest.TestCase):
    def test_brackets_over_numbered_staves_only_are_hidden(self):
        root = ET.fromstring("""<museScore><Score>
          <Part><Staff id="1"><StaffType><lines>1</lines><invisible>1</invisible></StaffType>
            <bracket type="0" span="2" col="0" visible="1"/></Staff></Part>
          <Part><Staff id="2"><StaffType><lines>1</lines><invisible>1</invisible></StaffType></Staff></Part>
          <Part><Staff id="3"><bracket type="1" span="2" col="0" visible="1"/></Staff><Staff id="4"/></Part>
        </Score></museScore>""")
        self.assertEqual(tool.hide_numbered_brackets(root), 1)
        spans = [b.get("visible") for b in root.iter("bracket")]
        self.assertEqual(spans, ["0", "1"])  # the piano's brace stays


class LayoutRequests(unittest.TestCase):
    def test_options(self):
        self.assertEqual(tool.layout_options(False, None, [], []), {})
        self.assertEqual(tool.layout_options(True, "4,5", ["2:+1", "6:-1"], ["2:3:9.5"]),
                         {"print": True, "systems": [4, 5], "moves": [[2, 1], [6, -1]], "gaps": [[2, 3, 9.5]]})
        for args in [("0,5", [], []), ("4,", [], []), (None, ["0:+1"], []), (None, ["2:2"], []),
                     (None, [], ["1:1:9"]), (None, [], ["1:2:0"]), (None, [], ["1:2:nan"])]:
            with self.assertRaises(ValueError):
                tool.layout_options(False, *args)

    def test_source_and_other_archive_entries_untouched(self):
        options = {"moves": [[1, 1]]}
        with tempfile.TemporaryDirectory() as tmp, tempfile.TemporaryDirectory() as staging:
            src = Path(tmp) / "source.mscz"
            with zipfile.ZipFile(src, "w") as archive:
                archive.writestr("score.mscx", '<museScore><Score><metaTag name="jianpuLayoutRequest"/></Score></museScore>')
                archive.writestr("other", b"kept")
            original = src.read_bytes()
            copy = tool.layout_source(src, staging, options)
            self.assertEqual(src.read_bytes(), original)
            self.assertEqual(json.loads(tool.read_mscx(copy).findtext("Score/metaTag")), options)
            with zipfile.ZipFile(copy) as archive:
                self.assertEqual(archive.read("other"), b"kept")


class PluginFiles(unittest.TestCase):
    def test_plugins_declare_metadata_before_first_brace(self):
        # MuseScore's legacy loader reads properties before the first "{".
        modes = {
            "HarpScoreJianpuPrint.qml": "printLayout",
            "HarpScoreJianpuLayout.qml": "layoutDialog",
            "HarpScoreJianpuSpacing.qml": "spacingOnly",
            "HarpScoreJianpuCurves.qml": "curvesOnly",
            "HarpScoreJianpuPartSpacing.qml": "partSpacingOnly",
            "HarpScoreJianpuChordTypography.qml": "chordTypographyOnly",
            "HarpScoreJianpuOctaveDots.qml": "octaveDotsOnly",
        }
        for qml in (ROOT / "plugins" / "HarpScore").glob("*.qml"):
            text = qml.read_text()
            if qml.name in modes:
                self.assertNotIn("{", text[:text.index("HarpScoreJianpu {")], qml.name)
                self.assertIn(f"{modes[qml.name]}: true", text, qml.name)
                self.assertNotIn("onRun:", text, qml.name)
                continue
            head = text[:text.index("MuseScore {")]
            self.assertNotIn("{", head, qml.name)
            self.assertIn('import "jianpu-core.js" as Core', text, qml.name)

    def test_chord_staff_uses_slash_heads_not_dead_cross(self):
        # A07a: slash heads; cross heads would turn reeds into dead notes.
        text = (ROOT / "plugins" / "HarpScore" / "HarpScoreEnsemble.qml").read_text()
        self.assertIn("note.headGroup = NoteHeadGroup.HEAD_LARGE_DIAMOND", text)
        self.assertIn("st.staffGenClef = true", text)
        self.assertIn("clef.concertClefType = ClefType.PERC", text)
        self.assertIn("clef.transposingClefType = ClefType.PERC", text)
        self.assertIn("formatChordHeads(ch, oneLine)", text)
        # D124/D128: names C H. n, Chord, DB H.; no short names (J14).
        self.assertIn('"C H. "', text)
        self.assertIn('role === "chord" ? "Chord" :', text)
        self.assertIn('setInstrumentAbbreviature(part, fraction(0, 1), "")', text)
        self.assertNotIn("HEAD_CROSS", text)
        self.assertIn("Direction.UP", text)  # D123
        self.assertNotIn("Direction.DOWN", text)
        # J10/A07a: dynamics get their own lane under the chord symbols.
        self.assertIn("placeDynamicsBelowSymbols", text)

    @unittest.skipUnless(NODE, "Node is needed to run the QML helper")
    def test_chord_heads_share_stem_anchor_and_keep_existing_slash_scale(self):
        text = (CORE.parent / "HarpScoreEnsemble.qml").read_text()
        helper = re.search(r"    function formatChordHeads\(ch, oneLine\).*?\n    }", text, re.S)
        self.assertIsNotNone(helper)
        subprocess.run([NODE, "-e", helper.group() + """
            const assert = require("node:assert/strict"), division = 480;
            const NoteHeadGroup = {HEAD_SLASH: 15, HEAD_LARGE_DIAMOND: 16};
            const NoteHeadType = {HEAD_AUTO: -1}, Direction = {UP: 1};
            for (const [group, ticks, small, expected] of [
                [24, 120, false, true], [0, 720, false, true],
                [24, 960, false, false], [15, 480, false, false],
                [16, 240, true, true]
            ]) {
                const notes = [{visible: false, pitch: 48, small: !expected},
                               {visible: true, pitch: 60, fixed: false, headGroup: group, small}];
                const chord = {notes, duration: {ticks}};
                formatChordHeads(chord, true);
                formatChordHeads(chord, true);
                assert.ok(notes.every(n => n.headType === NoteHeadType.HEAD_AUTO));
                assert.deepEqual(notes.map(n => [n.headGroup, n.small, n.visible, n.pitch]),
                    [[16, expected, false, 48], [16, expected, true, 60]]);
            }
        """], check=True)

    def test_numbered_spacing_matches_layouts(self):
        # J14: compact numbered spacing from the validated numbered layouts,
        # vertical spread off so short pages don't stretch the staves apart.
        text = (ROOT / "plugins" / "HarpScore" / "HarpScoreJianpu.qml").read_text()
        m = re.search(r"var dist = numberedStaves >= 4 \? ([\d.]+) : ([\d.]+);", text)
        self.assertIsNotNone(m)
        summer = ROOT / "layouts" / "summer"
        def style(name, key):
            return re.search(rf"<{key}>([^<]*)<", (summer / name).read_text()).group(1)
        self.assertEqual(float(m.group(1)), float(style("Quartet_Numbered.mss", "staffDistance")))
        self.assertEqual(float(m.group(1)), float(style("Quintet_Numbered.mss", "staffDistance")))
        self.assertEqual(float(m.group(2)), float(style("Duet_Numbered.mss", "staffDistance")))
        self.assertEqual(style("Quartet_Numbered.mss", "enableVerticalSpread"), "0")
        self.assertIn("enableVerticalSpread: false", text)
        # Barlines connect only with the one-line defaults.
        self.assertIn("staff.staffBarlineSpanFrom = 0;", text)
        self.assertIn("staff.staffBarlineSpanTo = 0;", text)
        # The staff edition's page breaks become line breaks on first run.
        self.assertIn("if (!rebuild) pageBreaksToLines();", text)
        # D130: try the slot beside the chord name, then clear the adjacent
        # staff only on the system where ink overlaps.
        self.assertIn("besideChordName(d, names[d.key], row)", text)
        self.assertIn("measure.vspacerUp(staff)", text)
        # D131/J08c: numbered staccato is a small x; the native dot stays
        # for playback, hidden.
        self.assertIn('id === 623 || id === 624', text)
        self.assertIn('arts[i].visible = false', text)
        self.assertIn('text: "x", size: 8', text)
        self.assertIn("hasAccent(chord) || !cursorAt", text)  # D132
        # J10: chord names drop below multi-level underlines when needed.
        self.assertIn("placeChordNames();", text)
        # J20: ⑧ clears the marks under it; each system's segment is
        # corrected against that system's digits.
        self.assertIn("raiseOctaveLines();", text)
        self.assertIn("segmentBases(c, segs.length)", text)
        # J14: tempo and rehearsal marks clear the overlay of their own bar;
        # a bottom Chord staff's names get room before the next system.
        self.assertIn("raiseSystemMarks();", text)
        # D134: mark heights follow the system's digits after the marks are
        # fixed; a tempo at a rehearsal letter sits right of it on one line;
        # a first-system mark never reaches into the title frame.
        body = text[text.index("function raiseSystemMarks()"):text.index("function fitUnderlines()")]
        self.assertLess(body.index("m.autoplace = false;"), body.index("var targets = marks.map("))
        self.assertIn("anchorY(targets[k].ref) - targets[k].rise", body)
        self.assertIn("inkBox(p.rm).r + 1.0 - inkBox(p.tempo).l", body)
        self.assertIn("a.rise = b.rise = Math.max(a.rise, b.rise);", body)
        self.assertIn("frame.type !== Element.VBOX", body)
        self.assertIn("frame.bottomGap =", body)
        # D135: meter labels, tempos and rehearsal marks clear the staccato x,
        # articulations and raised tuplet brackets; plain staff texts clear
        # raised accidentals and octave dots, then any tempo above them; a
        # Chord attack draws one tie arc.
        self.assertIn("function chordMarkObstacles()", text)
        self.assertIn("var t = c.chord.tuplet;", text)
        self.assertIn("chordMarkObstacles().forEach(function (o) { obstacles.push(o); });", body)
        self.assertIn("var glyphBoxes = labels ? (glyphs[index][staff] || []).map(inkBox) : [];", text)
        self.assertIn("o.type === Element.TEMPO_TEXT || o.type === Element.REHEARSAL_MARK", text)
        self.assertIn('var hiddenReed = role === "chord" && n > 0;', text)
        # J14/D133: every barline ends where the system's opening barline
        # does; the bottom staff keeps MuseScore's one-line defaults.
        self.assertNotIn("extendLastBarline", text)
        # Marks with no safe anchor float from the previous chord/rest by
        # time instead of being skipped.
        self.assertIn("fl = floatAnchor(cursor, staffIdx, at);", text)
        self.assertIn("placeFloating();", text)
        # J05/J21/J32: underlines fit their digits; hairpins, trills and ties
        # are placed against the overlay.
        for call in ("fitUnderlines();", "clearDigitUnderlines();", "separateOctaveDots(false);",
                     "placeHairpins();", "placeTrills();", "clearNumberedCurves(true);"):
            self.assertIn(call, text)
        self.assertLess(text.index("separateOctaveDots(false);"), text.index("centreArticulations();"))
        self.assertLess(text.index("separateOctaveDots(true);"), text.index("centreArticulations(true);"))
        self.assertLess(text.index("centreArticulations(true);"),
                        text.index("clearNumberedCurves(false, adjustedArticulations);"))
        self.assertIn('roles[curScore.nstaves - 1] === "chord"', text)


if __name__ == "__main__":
    unittest.main()
