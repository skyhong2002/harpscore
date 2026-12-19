"""Small synthetic shapes exercising the actual outlined SVG reader and CLI."""
import hashlib
import json
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
import xml.etree.ElementTree as ET

TOOLS = Path(__file__).resolve().parents[1] / "tools"
sys.path.insert(0, str(TOOLS))
import jianpu_collisions as audit  # noqa: E402


def mark(kind="StaffText", text="D♭7", box=(1, 1, 3, 3), **data):
    return dict({"kind": kind, "text": text, "box": box, "tick": 480,
                 "staff": 2, "part": "Chord", "measure": 9, "page": 1,
                 "overlay": kind == "StaffText"}, **data)


LABEL = '<path class="StaffText" fill="#000001" d="M10,10 L30,10 L30,30 L10,30 Z"/>'
MF = '<path class="Dynamic" d="M20,20 L42,20 L42,32 L20,32 Z"/>'
MF_MARK = mark("Dynamic", "dynamicMezzodynamicForte", (2, 2, 4.2, 3.2))
BRACKET = '<polyline class="Tuplet" fill="none" stroke="#000000" stroke-width="2" points="5,19 35,19"/>'
ARC = ('<path class="SlurSegment" fill="none" stroke="#000000" stroke-width="1" '
       'd="M0,31 C0,6 40,6 40,31"/>')


class CollisionTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.score = self.root / "example.mscx"
        self.score.write_bytes(b"<museScore/>")
        self.pages = self.root / "svg"
        self.pages.mkdir()
        self.out = self.root / "result"

    def export(self, pages, marks, **extra):
        layout = dict(schema=1, pages=len(pages), pageWidth=20, marks=marks, svgSha256={},
                      scoreSha256=hashlib.sha256(self.score.read_bytes()).hexdigest(), **extra)
        for i, contents in enumerate(pages, 1):
            path = self.pages / f"score-{i}.svg"
            path.write_text('<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 200 100">'
                            f'<desc>test</desc>{contents}</svg>', encoding="utf-8")
            layout["svgSha256"][path.name] = hashlib.sha256(path.read_bytes()).hexdigest()
        (self.pages / "layout.json").write_text(json.dumps(layout), encoding="utf-8")

    def run_audit(self):
        return audit.analyze(self.score, self.pages, self.out)

    def test_page_mapping_crop_and_repeatable_cli(self):
        distant = '<path class="StaffText" d="M140,30 L150,30 L150,45 L140,45 Z"/>'
        self.export([LABEL]*9 + [LABEL + MF + distant + "<script>unsafe()</script>"],
                    [mark(page=i) for i in range(1, 11)] + [dict(MF_MARK, page=10)])
        report = self.run_audit()
        self.assertEqual(len(report["coverage"]), 10)
        issue, = report["issues"]
        self.assertEqual((issue["page"], issue["part"], issue["measure"]), (10, "Chord", 9))
        self.assertEqual(issue["marks"], ["StaffText D♭7", "Dynamic mf"])
        self.assertEqual(issue["confidence"], "high")
        self.assertAlmostEqual(issue["overlapSp2"], 1.0)
        crop = (self.out / issue["crop"]).read_bytes()
        self.assertNotIn(b"unsafe", crop)
        self.assertNotIn(b"M140", crop)
        self.assertEqual(len(ET.fromstring(crop).findall(audit.SVG + "path")), 2)
        second = self.root / "repeat"
        subprocess.run([sys.executable, str(TOOLS / "jianpu_collisions.py"),
                        "--score", str(self.score), "--svg-dir", str(self.pages),
                        "--output", str(second)], check=True, capture_output=True)
        self.assertEqual((second / "report.json").read_bytes(), (self.out / "report.json").read_bytes())
        self.assertEqual((second / issue["crop"]).read_bytes(), crop)
        with self.assertRaisesRegex(ValueError, "empty report"):
            self.run_audit()

    def test_duplicate_dynamics_at_same_position_retain_all_pairs(self):
        self.export([LABEL.replace("10,", "80,").replace("30,", "90,") + MF*4],
                    [mark(box=(8, 1, 9, 3))] + [dict(MF_MARK, tick=i) for i in range(4)])
        pairs = self.run_audit()["issues"]
        self.assertEqual(len(pairs), 6)
        self.assertEqual(len({tuple(sorted(pair["ticks"])) for pair in pairs}), 6)
        self.assertTrue(all(p["kind"] == "Dynamic/Dynamic" for p in pairs))

    def test_identical_curves_at_same_tick_differ_from_overlapping_strokes(self):
        arc = ARC.replace("SlurSegment", "TieSegment")
        tie = mark("TieSegment", "", (0, 0.6, 4, 3.1), isSpan=True)
        shifted = arc.replace('d="', 'transform="matrix(1,0,0,1,0.25,0)" d="')
        self.export([LABEL + arc*2, LABEL + arc + shifted],
                    [mark(), tie, dict(tie), mark(page=2), dict(tie, page=2), dict(tie, page=2)])
        report = self.run_audit()
        self.assertEqual([p["coincidentCurves"] for p in report["coverage"]], [1, 0])
        self.assertEqual([p["page"] for p in report["issues"] if p["kind"] == "TieSegment/TieSegment"], [2])

    def test_rotated_native_shape_does_not_abort_the_page(self):
        arpeggio = ('<path class="Arpeggio" transform="matrix(0,-0.685714,0.685714,0,24,32)" '
                    'd="M2,5 L5,8 L4,12 Z"/>')
        self.export([LABEL + arpeggio + MF], [mark(), MF_MARK])
        issues = self.run_audit()["issues"]
        self.assertEqual({i["kind"] for i in issues}, {"Arpeggio/StaffText", "Dynamic/StaffText"})
        issue = next(i for i in issues if i["kind"] == "Arpeggio/StaffText")
        self.assertIn("matrix(0,-0.685714", (self.out / issue["crop"]).read_text())

    def test_multifont_label_paths_are_one_annotation(self):
        # Two fragments of one chord name overlap each other and the same mf.
        self.export([LABEL + LABEL.replace("10,10", "11,10") + MF], [mark(), MF_MARK])
        issue, = self.run_audit()["issues"]
        self.assertEqual(issue["kind"], "Dynamic/StaffText")

    def test_native_marks_can_obscure_a_numbered_digit(self):
        kinds = ["Ornament", "TrillSegment", "Fermata", "Lyrics", "Arpeggio",
                 "SystemText", "VoltaSegment", "Breath", "GlissandoSegment"]
        self.export([LABEL + MF.replace("Dynamic", kind) for kind in kinds],
                    [mark(page=i+1) for i in range(len(kinds))])
        issues = self.run_audit()["issues"]
        self.assertEqual([i["marks"][1] for i in issues], kinds)

    def test_unmatched_dynamics_and_tuplets_warn_even_without_a_location(self):
        self.export([LABEL + MF*2 + BRACKET], [mark()])
        report = self.run_audit()
        page, = report["coverage"]
        self.assertEqual((page["unmatchedDynamicPaths"], page["unmatchedTupletPaths"]), (2, 1))
        self.assertEqual(len(report["warnings"]), 2)
        self.assertTrue(all("Page 1" in w for w in report["warnings"]))

    def test_clipped_barline_and_invisible_marks(self):
        bar = ('<defs><clipPath id="1"><path d="M0,40 L50,40 L50,80 L0,80 Z"/></clipPath></defs>'
               '<polyline class="BarLine" fill="none" stroke="#000" stroke-width="2" '
               'points="14,5 14,70" clip-path="url(#1)"/>')
        transparent = MF.replace("<path", '<path fill-opacity="0"')
        self.export([LABEL + bar + transparent], [mark(), MF_MARK])
        self.assertFalse(self.run_audit()["issues"])

    def test_curve_uses_contour_instead_of_control_bounds(self):
        # Control hull covers the numeral, but the actual arch passes above it.
        arch = ARC.replace("0,6 40,6", "0,-20 40,-20")
        self.export([LABEL + arch, LABEL + ARC], [mark(), mark(page=2, measure=10)])
        issue, = self.run_audit()["issues"]
        self.assertEqual((issue["page"], issue["measure"]), (2, 10))
        self.assertEqual(issue["kind"], "SlurSegment/StaffText")

    def test_tuplet_bracket_stroke_width_and_open_counter(self):
        hollow = LABEL.replace('d="', 'fill-rule="evenodd" d="').replace(
            ' Z"', ' Z M12,12 L28,12 L28,28 L12,28 Z"')
        inside = BRACKET.replace("5,19 35,19", "13,19 27,19")
        touching = BRACKET.replace("5,19 35,19", "5,9.5 35,9.5")
        self.export([hollow + inside, LABEL + touching], [mark(), mark(page=2)])
        issue, = self.run_audit()["issues"]
        self.assertEqual((issue["page"], issue["kind"]), (2, "StaffText/Tuplet"))

    def test_dashed_octave_line_gap_is_empty(self):
        line = ('<polyline class="TextLineSegment" fill="none" stroke="#000001" '
                'stroke-dasharray="8,24" stroke-width="2" points="0,20 40,20"/>')
        self.export([LABEL + line, LABEL + line.replace("8,24", "18,14")], [mark(), mark(page=2)])
        issue, = self.run_audit()["issues"]
        self.assertEqual(issue["page"], 2)

    def test_spanner_crossing_locates_hit_not_start(self):
        line = BRACKET.replace("Tuplet", "TextLineSegment").replace("#000000", "#000001")
        self.export([LABEL + line.replace("5,19 35,19", "55,19 85,19") +
                     ARC.replace("d=", 'transform="matrix(1,0,0,1,50,0)" d=')],
                    [mark(), mark("SlurSegment", "", (5, 0.6, 9, 3.1), isSpan=True)],
                    measures=[dict(page=1, measure=9, system=3, left=0, right=4),
                              dict(page=1, measure=10, system=3, left=4, right=12)])
        issue, = self.run_audit()["issues"]
        self.assertTrue(issue["estimated"])
        self.assertEqual((issue["measure"], issue["system"], issue["confidence"]), (10, 3, "review"))

    def test_unassigned_location_is_never_invented(self):
        line = BRACKET.replace("Tuplet", "TextLineSegment").replace("#000000", "#000001")
        self.export([LABEL + line.replace("5,19 35,19", "55,19 85,19") +
                     ARC.replace("d=", 'transform="matrix(1,0,0,1,50,0)" d=')], [mark()])
        issue, = self.run_audit()["issues"]
        self.assertEqual((issue["measure"], issue["part"], issue["confidence"]), (None, None, "review"))

    def test_mixed_score_ignores_native_piano_pairs_and_flags_empty_pages(self):
        piano = MF.replace("path", 'path transform="matrix(1,0,0,1,50,0)"')
        self.export([LABEL + piano*2, piano],
                    [mark(), dict(MF_MARK, box=(7, 2, 9.2, 3.2), part="Piano", staff=3)])
        result = self.run_audit()
        self.assertFalse(result["issues"])
        self.assertIn("Page 2", result["warnings"][0])

    def test_missing_export_or_overlay_cannot_pass(self):
        self.export([LABEL, LABEL], [mark(), mark(page=2)])
        (self.pages / "score-2.svg").unlink()
        with self.assertRaisesRegex(ValueError, "Missing"):
            self.run_audit()
        self.export([LABEL.replace("#000001", "#000000")], [mark(overlay=False)])
        with self.assertRaisesRegex(ValueError, "No HarpScore"):
            self.run_audit()

    def test_mismatched_score_and_stale_render_are_rejected(self):
        self.export([LABEL], [mark()])
        self.score.write_bytes(b"changed")
        with self.assertRaisesRegex(ValueError, "Wrong score"):
            self.run_audit()
        self.export([LABEL], [mark()])
        (self.pages / "score-1.svg").write_bytes(b"changed")
        with self.assertRaisesRegex(ValueError, "hash"):
            self.run_audit()
        self.assertFalse((self.out / "report.json").exists())


if __name__ == "__main__":
    unittest.main()
