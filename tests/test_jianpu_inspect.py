"""Inspection orchestration and the native checks used by the render gate."""
from contextlib import redirect_stderr, redirect_stdout
from io import StringIO
import json
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import patch
from xml.etree import ElementTree as ET

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tools"))
import harpscore_jianpu as cli  # noqa: E402
import jianpu_inspect as audit  # noqa: E402


class InspectionTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.work = Path(temp.name)
        self.source = self.work / "譜 example.mscz"
        self.source.write_bytes(b"source")
        self.output = self.work / "new"
        self.plugins = self.work / "plugins"
        self.installed = self.plugins / "harpscore"
        self.installed.mkdir(parents=True)
        (self.installed / "last-run.json").write_bytes(b"keep")

    def inspect(self, *args):
        return audit.inspect_score(self.source, self.output, *args, mscore=sys.executable,
                                   plugin_root=self.plugins)

    def test_unique_extension_cleanup_and_no_overwrite(self):
        def failed(mscore, score, flag, dest, extension, uri):
            name = uri.split("/")[-2]
            self.assertNotEqual(name, "harpscore")
            self.assertTrue((self.plugins / name / "JianpuGeometry.qml").is_file())
            self.assertEqual(score, self.source.resolve())
            Path(dest).write_bytes(b"incomplete")
            raise ValueError("export failed")

        with patch.object(audit, "run", side_effect=failed) as run:
            with self.assertRaisesRegex(ValueError, "export failed"):
                self.inspect(True)
            with self.assertRaises(FileExistsError):
                self.inspect()
            run.assert_called_once()
        self.assertEqual(self.source.read_bytes(), b"source")
        self.assertFalse((self.output / "summary.json").exists())
        self.assertEqual(list(self.plugins.iterdir()), [self.installed])
        self.assertEqual((self.installed / "last-run.json").read_bytes(), b"keep")

    def test_reject_mismatched_first_page(self):
        def exported(mscore, *args):
            if args[0] == "-j":
                page = Path(json.loads(Path(args[1]).read_text())[0]["out"][0])
                for n in (1, 2):
                    page.with_name(f"page-{n}.svg").write_bytes(b"another version")
            else:
                Path(args[2]).write_bytes(b"first")
                temp = self.plugins / args[-1].split("/")[-2]
                (temp / "layout.json").write_text('{"schema":1,"pages":2}')

        with patch.object(audit, "run", side_effect=exported):
            with self.assertRaisesRegex(ValueError, "page one changed"):
                self.inspect()
        self.assertFalse((self.output / "svg/layout.json").exists())
        self.assertFalse((self.output / "summary.json").exists())

    def test_review_page_escapes_labels_and_distinguishes_unchecked_music(self):
        report = {"coverage": [{"page": 1, "issues": 1}], "issues": [
            dict(page=1, part="<script>1</script>", staff=2, measure=3, marks=["x", "mf"],
                 confidence="review", estimated=True, ticks=[1920, 2400], crop="crops/p001-0001.svg")]}
        summary = dict(musicUnchanged=None, renderer="Studio", harpscore="0",
                       warnings=['a & b'], pages=1, issues=1)
        audit.write_index(self.work, summary, report, [Path("page-1.svg")])
        html = (self.work / "index.html").read_text()
        self.assertNotIn("<script>", html)
        for label in ("&lt;script&gt;", "a &amp; b", "estimated", "Not compared", "m. 3",
                      "report/crops/p001-0001.svg", "svg/page-1.svg", 'href="#p1"', 'id="p1"',
                      "tick 1920 × 2400"):
            self.assertIn(label, html)
        self.assertNotIn("regression/", html)

    def test_warning_ticks_map_to_reopened_pages_and_skip_local_ticks(self):
        warnings = ["Chord dynamic on staff 5 at tick 3840: check clearance below symbols",
                    "Check adjusted tuplet on staff 1 at tick 4319",
                    "staff 1 measure 79: octave 4 at tick 0"]
        measures = [dict(page=1, measure=1, tick=0), dict(page=2, measure=3, tick=3840)]
        self.assertEqual(audit.locate_warnings(warnings, measures),
                         ["p. 2 · m. 3 · " + w for w in warnings[:2]] + warnings[2:])

    def test_cli_blocks_music_difference_even_on_clear_pages(self):
        with patch.object(audit, "inspect_score", return_value={"issues": 0, "musicUnchanged": False}):
            with redirect_stdout(StringIO()):
                self.assertEqual(cli.main(["inspect", "a.mscz", "out", "--rebuild"]), 1)

    def test_missing_renderer_means_incomplete_check(self):
        with patch.object(audit, "find_mscore", side_effect=SystemExit("MuseScore not found")):
            with redirect_stderr(StringIO()), self.assertRaises(SystemExit) as error:
                cli.main(["inspect", str(self.source), str(self.output)])
            self.assertEqual(error.exception.code, 2)


class NativeInspectionTests(unittest.TestCase):
    def test_linked_rest_heading_can_materialize_type_style_only(self):
        text = "<text><sym>metNoteQuarterUp</sym> = 90</text>"
        original = f"<StaffText><eid>head</eid>{text}</StaffText>"
        linked = ('<StaffText><linkedTo>head</linkedTo><size>9</size>'
                  f'<bold>1</bold><italic>1</italic>{text}</StaffText>')
        def check(heading):
            staff = ET.fromstring(f"<Staff><Measure><voice>{original}<Rest/></voice></Measure>"
                                  "<Measure><multiMeasureRest>2</multiMeasureRest>"
                                  f"<voice>{heading}<Rest/></voice></Measure></Staff>")
            return list(cli.played_measures(staff))
        self.assertEqual(len(check(linked)), 1)
        for bad in (linked.replace("90", "91"), linked.replace("head", "other"),
                    linked.replace("<linkedTo>head</linkedTo>", "")):
            with self.assertRaises(ValueError):
                check(bad)

    def test_display_rest_annotations_must_match_the_original(self):
        rest = "<Rest><durationType>measure</durationType><duration>1/1</duration></Rest>"
        tempo = "<Tempo><tempo>1.5</tempo><eid>source</eid></Tempo>"
        copy = "<Tempo><tempo>1.5</tempo><eid>id</eid><linkedTo>source</linkedTo></Tempo>"
        bar = f"<Measure><voice>{tempo}{rest}</voice></Measure>"
        def events(mark=None):
            display = ("" if mark is None else f"<Measure><multiMeasureRest>2</multiMeasureRest>"
                       f"<voice>{mark}{rest}</voice></Measure>")
            return cli.native_events(ET.fromstring(
                f'<museScore><Score><Staff id="1">{bar}{display}{bar}</Staff></Score></museScore>'))
        self.assertEqual(events(copy), events())
        for bad in (copy + copy, copy.replace("1.5", "2"), copy.replace("source", "other"), "<Mystery/>"):
            with self.assertRaises(ValueError):
                events(bad)

    def test_display_rest_does_not_shift_subsequent_events(self):
        rest = '<Measure><voice><Rest><durationType>measure</durationType><duration>1/1</duration></Rest></voice></Measure>'
        display = ('<Measure len="2/1"><multiMeasureRest>2</multiMeasureRest><voice>'
                   '<Rest><durationType>measure</durationType><duration>2/1</duration></Rest></voice></Measure>')
        def events(copy, second=rest):
            return cli.native_events(ET.fromstring(
                f'<museScore><Score><Staff id="1">{rest}{copy}{second}</Staff></Score></museScore>'))
        self.assertEqual(events(display), events(""))
        self.assertNotEqual(events(display, ""), events(""))
        for extra in ("<Chord/>", "<Dynamic/>"):
            with self.assertRaises(ValueError):
                events(display.replace("</voice>", extra + "</voice>"))

    def test_ornament_change_is_a_native_difference(self):
        root = cli.read_mscx(ROOT / "tests/fixtures/collisions/ornaments.mscx")
        original = cli.native_events(root)
        root.find(".//Chord/Ornament/subtype").text = "ornamentTurn"
        self.assertNotEqual(original, cli.native_events(root))
