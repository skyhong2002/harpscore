"""Conservative selection, identity and rollback for rendered clearance."""
import copy
from pathlib import Path
import sys
import tempfile
from types import SimpleNamespace
import unittest
from unittest.mock import patch
import xml.etree.ElementTree as ET

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tools"))
from harpscore_jianpu import finish_numbered  # noqa: E402
import jianpu_clearance as c  # noqa: E402
import jianpu_inspect as audit  # noqa: E402


def shape(kind, text="", overlay=True, box=(10, 10, 11, 11), **extra):
    mark = dict(kind=kind, text=text, staff=1, system=1, measure=1, tick=0,
                overlay=overlay, box=box)
    mark.update(extra)
    return SimpleNamespace(mark=mark, kind=kind, box=box, overlay=overlay)


def item(measure=1):
    return dict(page=1, staff=1, system=1, measure=measure, ticks=[0, None], staves=[1, None],
                marks=["StaffText 4/4", "MeasureNumber"], estimated=False, confidence="high",
                kind="MeasureNumber/StaffText", pointSp=[11, 10], overlapSp2=0.01)


class Selection(unittest.TestCase):
    def setUp(self):
        fixture = ROOT / "tests/fixtures/collisions/clearance.mscx"
        self.bar = dict(measureId="m", page=1, measure=1, system=1, tick=0, left=3, right=11)
        self.plan = c.Planner(fixture, fixture, {"staves": [1, 2, 3, 4, 5]},
                              {"measures": [self.bar]}, {"pageWidth": 80})
        self.meter = shape("StaffText", "4/4")
        self.octave = shape("TextLineSegment", octave=True)

    def suggest(self, a, b, **kwargs):
        i = dict(item(), **kwargs)
        self.plan.suggest(a, b, i, [a, b], [a.mark, b.mark], {1: self.bar})

    def test_only_numbered_meter_and_confirmed_octave_in_same_row(self):
        self.suggest(self.meter, self.octave, estimated=True)
        self.suggest(self.meter, self.octave, confidence="review")
        for bad in (dict(octave=False), dict(overlay=False), dict(staff=2), dict(system=2)):
            self.suggest(self.meter, shape("TextLineSegment", **dict({"octave": True}, **bad)))
        self.suggest(shape("StaffText", "4/4", False), self.octave)
        self.suggest(shape("StaffText", "6"), self.octave)
        self.assertFalse(self.plan.jobs)
        self.suggest(self.octave, self.meter)
        self.suggest(self.meter, shape("MeasureNumber", overlay=False))
        job, = self.plan.jobs.values()
        self.assertEqual(job["targets"], [9, 10])
        self.assertEqual(job["kind"], "meter")

    def test_no_vacancy_and_page_edge(self):
        obstacle = shape("Frame", box=(1, 1, 20, 20))
        self.assertIsNone(c.vacant_offset(self.meter.mark, [self.meter, obstacle], True, 80))
        self.assertIsNone(c.vacant_offset(self.meter.mark, [self.meter], False, 11))
        mark = shape("StaffText", box=(5, 1, 6, 2))
        self.assertIsNone(c.vacant_offset(mark.mark, [mark], False, 80))

    def test_cannot_jump_over_another_staff(self):
        obstacle = shape("StaffText", staff=2, box=(10, 8.6, 11, 9.1))
        blocker = shape("StaffText", box=(10, 9.5, 11, 10.5))
        self.assertIsNone(c.vacant_offset(self.meter.mark, [self.meter, obstacle, blocker], False, 80))

    def test_unknown_ink_blocks_travel_except_the_original_barline_or_number(self):
        note = shape("NoteHead", overlay=False, box=(10, 8.6, 11, 9.1))
        note.mark = None
        blocker = shape("StaffText", box=(10, 9.5, 11, 10.5))
        self.assertIsNone(c.vacant_offset(self.meter.mark, [self.meter, note, blocker], False, 80))
        for kind in ("MeasureNumber", "BarLine"):
            native = shape(kind, overlay=False)
            native.mark = None
            self.assertIsNotNone(c.vacant_offset(self.meter.mark, [self.meter, native], True, 80))

    def test_bind_new_measure_only_after_save(self):
        score = ET.fromstring('<museScore><Score><metaTag name="jianpuClearanceMargins">'
                              '{"2":{"tick":1920}}</metaTag><Staff><Measure><eid>A</eid></Measure>'
                              '<Measure><eid>B</eid></Measure></Staff></Score></museScore>')
        invalid = copy.deepcopy(score)
        invalid.find("Score/Staff/Measure/eid").text = "B"
        with self.assertRaisesRegex(ValueError, "cannot identify"):
            finish_numbered(invalid, True)
        finish_numbered(score, True)
        self.assertEqual(score.findtext("Score/metaTag"), '{"B":{"tick":1920}}')

    def test_reopened_label_checked_against_all_ink(self):
        label = shape("StaffText", "rit.", False)
        job = dict(kind="label", page=1, staff=1, measure=1, tick=0, text="rit.")
        check = c.PlacementCheck([job])
        tempo = shape("Tempo", overlay=False)
        tempo.mark = None
        check.check_page(1, [label, tempo], [label.mark])
        self.assertEqual(check.pending, [job])
        check.check_page(1, [label], [label.mark])
        self.assertFalse(check.pending)

    def test_only_unique_default_label_lifted_on_first_pass(self):
        def label(tags=""):
            return ET.fromstring(f"<StaffText>{tags}<text>rit.</text></StaffText>")
        original, placed = self.plan.source[0][0], self.plan.numbered[0][0]
        original.append(label())
        self.assertFalse(c.automatic_label(original, placed, "rit."))
        placed.append(label('<offset x="0" y="-2"/>'))
        self.suggest(shape("StaffText", "rit.", False), self.octave)
        job, = self.plan.jobs.values()
        self.assertEqual(job["kind"], "label")
        self.assertLess(job["dy"], 0)
        self.assertEqual(job["dx"], 0)
        for manual in ("<offset/>", "<pos/>", "<autoplace>0</autoplace>", "<placement>below</placement>"):
            source = ET.Element("Measure")
            source.append(label(manual))
            self.assertFalse(c.automatic_label(source, placed, "rit."))
        original.append(label())
        self.assertFalse(c.automatic_label(original, placed, "rit."))

    def test_margin_requires_spare_room_all_numbered_and_matching_record(self):
        digit = shape("StaffText", "0")
        barline = shape("BarLine", overlay=False)

        def suggest():
            self.suggest(digit, barline, kind="BarLine/StaffText")
        self.plan.all_numbered = False
        suggest()
        self.plan.all_numbered = True
        self.bar["left"] = 9
        suggest()
        self.bar["left"] = 3
        ET.SubElement(self.plan.source[0][0], "leadingSpace").text = "0.7"
        self.bar.update(openingSpace=0.2, closingSpace=0.7)
        self.plan.margins = {"other": dict(start=0.2, end=0.7, tick=0)}
        suggest()
        self.plan.margins["m"] = dict(tick=1920, end=0.7)
        for value in (0.3, "0.2", True, float("nan"), float("inf")):
            self.plan.margins["m"]["start"] = value
            suggest()
        self.assertFalse(self.plan.jobs)
        self.plan.margins["m"]["start"] = 0.200001
        suggest()
        job, = self.plan.jobs.values()
        self.assertEqual(job["dx"], 0.48)
        self.assertEqual(job["kind"], "margin")


class Acceptance(unittest.TestCase):
    def setUp(self):
        self.layout = dict(pages=1, systems=[1], marks=[], measures=[dict(page=1, system=1, measure=1, tick=0)])
        self.old = dict(issues=[item(), item(2)], warnings=[],
                        coverage=[dict(paths={"StaffText": 2}, overlayTextPaths=2, unmatchedTextPaths=0)])
        self.new = copy.deepcopy(self.old)
        self.new["issues"].pop(0)
        self.jobs = [{"kind": "margin", "targets": [1]}]

    def reject(self, layout=None):
        return c.rejection(self.old, self.new, self.layout, layout or self.layout, self.jobs)

    def test_identity_includes_ticks_but_not_render_order(self):
        issue, = self.new["issues"]
        for key in ("marks", "ticks", "staves"):
            issue[key].reverse()
        self.assertIsNone(self.reject())
        issue["ticks"][1] = 480
        self.assertIn("new ink", self.reject())

    def test_unrelated_contact_must_not_worsen(self):
        self.old["issues"][1].update(overlapSp2=0.001, confidence="review")
        other = self.new["issues"][0]
        other.update(overlapSp2=0.9, confidence="review")
        self.assertIn("larger", self.reject())
        other.update(overlapSp2=0.0011, confidence="high")
        self.assertIn("higher confidence", self.reject())
        other.update(confidence="review")
        self.assertIsNone(self.reject())

    def test_partial_fix_and_extra_occurrence_are_rejected(self):
        self.jobs[0]["targets"].append(2)
        self.assertIn("remains", self.reject())
        self.new["issues"].append(item(2))
        self.assertIn("new ink", self.reject())

    def test_layout_drift_missing_ink_and_warnings(self):
        for change in (dict(systems=[2]), dict(pages=2), dict(measures=[]), dict(marks=[{"staff": 2}])):
            self.assertTrue(self.reject(dict(self.layout, **change)))
        for change in (dict(unmatchedTextPaths=1), dict(overlayTextPaths=1), dict(paths={})):
            self.new["coverage"][0] = dict(self.old["coverage"][0], **change)
            self.assertTrue(self.reject())
        self.new["coverage"] = self.old["coverage"]
        self.new["warnings"].append("check")
        self.assertIn("warning", self.reject())

    def test_trial_does_not_replace_first_on_failure(self):
        with tempfile.TemporaryDirectory() as temp:
            output = Path(temp)
            (output / "numbered.mscz").write_bytes(b"first")
            (output / "before.mid").write_bytes(b"original")

            def render(mscore, plugin, target, folder, midi):
                midi.write_bytes(b"original")
                return self.layout

            def retry():
                return audit.try_clearance(None, output, None, None, self.layout,
                                           {"warnings": []}, self.old, self.jobs)

            result = dict(staves=[1], verify=[], warnings=[], clearanceApplied=1)
            with patch.object(audit, "convert", return_value=result), \
                    patch.object(audit, "render", side_effect=render), patch.object(audit, "analyze", return_value=self.old):
                self.assertTrue(retry()[-1])
                self.assertFalse((output / "trial").exists())
                (output / "before.mid").write_bytes(b"different")
                with self.assertRaisesRegex(ValueError, "changed playback"):
                    retry()
            self.assertEqual((output / "numbered.mscz").read_bytes(), b"first")
            self.assertFalse((output / "summary.json").exists())
