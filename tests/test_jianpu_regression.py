"""Native and MIDI release gates, independent of a local MuseScore installation."""
import contextlib
import hashlib
import io
import json
from pathlib import Path
import struct
import sys
import tempfile
import unittest
import zipfile

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tools"))
import jianpu_regression as regression

FIXTURE = ROOT / "tests" / "fixtures" / "collisions" / "dense.mscx"
END = b"\0\xff\x2f\0"


def midi(*tracks):
    result = b"MThd" + struct.pack(">IHHH", 6, int(len(tracks) > 1), len(tracks), 480)
    for data in tracks:
        result += b"MTrk" + struct.pack(">I", len(data)) + data
    return result


def one_note(pitch=60, onset=0, duration=90, velocity=73, program=22):
    return midi(bytes([0, 0xc0, program, onset, 0x90, pitch, velocity, duration, 0x80, pitch, 0]) + END)


class MidiTests(unittest.TestCase):
    def test_unisons_running_status_multibyte_time_and_extra_releases(self):
        # Repeated key on track 2, a zero-velocity note-on release, and
        # a release on another channel emitted by some piano exports.
        first = b"\0\xff\x51\x03\x07\xa1\x20\0\xf0\x02\x01\xf7"
        second = (b"\0\x91\x3c\x42\0\x3c\x41\x81\x00\x3c\0"
                  b"\x01\x81\x3c\x20\0\x92\x3c\0")
        events = regression.midi_events(midi(first + END, second + END))
        self.assertEqual(events["notes"], [(2, 1, 60, 0, 128, 66), (2, 1, 60, 0, 129, 65)])
        self.assertEqual(events["extraNoteOffs"], [(2, 2, 60, 129, 0)])

    def test_incomplete_or_empty_midi_cannot_pass_even_if_identical(self):
        for payload in (b"", one_note()[:-1], one_note() + b"?", midi(END),
                        midi(b"\0\x90\x40\x3c" + END), midi(b"\0\x40\x3c" + END),
                        midi(b"\xff\xff\xff\xff\0" + END), midi(b"\0\x90\x80\x20" + END)):
            with self.subTest(payload=payload), self.assertRaises(ValueError):
                regression.midi_events(payload)


class ComparisonTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        self.before = FIXTURE
        self.after = self.root / "after.mscz"
        self.score(FIXTURE.read_text(encoding="utf-8"))
        self.a = self.root / "before.mid"
        self.b = self.root / "after.mid"
        for p in (self.a, self.b):
            p.write_bytes(one_note())
        self.output = self.root / "evidence"

    def score(self, xml):
        with zipfile.ZipFile(self.after, "w") as archive:
            archive.writestr("after.mscx", xml)

    def compare(self, *folders):
        return regression.compare(self.before, self.after, self.a, self.b, self.output, *folders)

    def cli(self):
        args = ["--before", self.before, "--after", self.after, "--before-midi", self.a,
                "--after-midi", self.b, "--output", self.output]
        with contextlib.redirect_stdout(io.StringIO()), contextlib.redirect_stderr(io.StringIO()):
            return regression.main(list(map(str, args)))

    def test_layout_only_keeps_both_native_and_midi_evidence(self):
        xml = self.before.read_text(encoding="utf-8").replace("<subtype>line", "<subtype>page")
        self.score(xml)
        self.assertEqual(self.cli(), 0)
        report = json.loads((self.output / "regression.json").read_text())
        self.assertTrue(report["ok"])
        self.assertNotEqual(report["native"]["before"]["sha256"], report["native"]["after"]["sha256"])
        for kind in ("native", "midi"):
            self.assertEqual((self.output / f"before-{kind}.json").read_bytes(),
                             (self.output / f"after-{kind}.json").read_bytes())

    def test_same_midi_cannot_mask_changed_native_data(self):
        for i, (old, new) in enumerate([
                ("<pitch>85", "<pitch>84"),
                ("<durationType>eighth", "<durationType>16th"),
                ("<actualNotes>3", "<actualNotes>5"),
                ("<Chord>", "<location><fractions>1/16</fractions></location><Chord>"),
                ("<Note>", "<Note><velocity>53</velocity>"),
                ("<fractions>-3/4", "<fractions>-1/4")]):
            self.output = self.root / str(i)
            self.score(self.before.read_text(encoding="utf-8").replace(old, new, 1))
            with self.subTest(old=old):
                self.assertEqual(self.cli(), 1)
                report = json.loads((self.output / "regression.json").read_text())
                self.assertTrue(report["native"]["differences"]["1"])
                self.assertTrue(report["midi"]["byteEqual"])

    def test_midi_changes_block_even_with_equal_native_events(self):
        for field in ("pitch", "onset", "duration", "velocity", "program"):
            with self.subTest(field=field):
                self.output = self.root / field
                self.b.write_bytes(one_note(**{field: 1}))
                self.assertEqual(self.cli(), 1)
                result = json.loads((self.output / "regression.json").read_text())
                self.assertFalse(result["ok"])
                self.assertFalse(result["midi"]["byteEqual"])
                self.assertEqual(result["midi"]["notesEqual"], field == "program")

    def test_short_trill_auxiliary_pitch_blocks_layout_only_delivery(self):
        # Minimal MIDI excerpt from the first beat of the synthetic fixture.
        # Changing the staff line can move just the played neighbour.
        def attack(neighbour):
            return midi(b"\0\x90\x48\x50\x3b\x48\0" +
                        bytes([1, neighbour, 80, 59, neighbour, 0]) +
                        b"\x01\x48\x50\x82\x67\x48\0" + END)

        self.before = FIXTURE.with_name("ornaments.mscx")
        self.score(self.before.read_text(encoding="utf-8"))
        self.a.write_bytes(attack(74))
        self.b.write_bytes(attack(79))
        result = self.compare()
        self.assertTrue(result["native"]["equal"])
        self.assertFalse(result["ok"])
        self.assertEqual(result["midi"]["noteDifferences"], {
            "removed": {"count": 1, "first": (1, 0, 74, 60, 59, 80)},
            "added": {"count": 1, "first": (1, 0, 79, 60, 59, 80)},
        })

    def test_does_not_overwrite_or_certify_missing_evidence(self):
        self.output.mkdir()
        sentinel = self.output / "private"
        sentinel.write_text("preserve")
        with self.assertRaises(ValueError):
            self.compare()
        self.assertEqual(sentinel.read_text(), "preserve")
        self.output = self.root / "new"
        self.b = self.a
        with self.assertRaises(ValueError):
            self.compare()
        self.b.write_bytes(b"")
        self.b = self.root / "after.mid"
        with self.assertRaises(SystemExit) as exc:
            self.cli()
        self.assertEqual(exc.exception.code, 2)
        self.assertFalse((self.output / "regression.json").exists())

    def render(self, score, pages, performance=None):
        folder = self.root / score.stem
        folder.mkdir()
        hashes = {}
        for i in range(1, pages + 1):
            p = folder / f"score-{i}.svg"
            p.write_text(f'<svg xmlns="http://www.w3.org/2000/svg"><title>Page {i}</title></svg>')
            hashes[p.name] = hashlib.sha256(p.read_bytes()).hexdigest()
        manifest = dict(schema=1, scoreSha256=hashlib.sha256(score.read_bytes()).hexdigest(),
                        svgSha256=hashes, pages=pages, midiSha256=hashlib.sha256(performance or one_note()).hexdigest())
        (folder / "layout.json").write_text(json.dumps(manifest))
        return folder

    def test_page_pairs_are_numeric_and_include_added_or_removed_pages(self):
        folders = self.render(self.before, 10), self.render(self.after, 9)
        result = self.compare(*folders)
        self.assertEqual(len(result["pages"]), 10)
        for pair in result["pages"][:9]:
            self.assertEqual(pair["before"], pair["after"])
        self.assertIsNone(result["pages"][-1]["after"])
        html = (self.output / "pages.html").read_text()
        self.assertEqual(html.count("data:image/svg+xml;base64,"), 19)
        self.assertIn('href="#p10"', html)
        self.assertIn('id="p10"', html)
        self.assertIn("No page", html)

    def test_stale_score_or_page_cannot_be_used_for_visual_comparison(self):
        before, after = self.render(self.before, 1), self.render(self.after, 1)
        with self.assertRaises(ValueError):
            self.compare(after, before)
        (after / "score-1.svg").write_text("<svg/>")
        with self.assertRaises(ValueError):
            self.compare(before, after)
        self.assertFalse((self.output / "regression.json").exists())

    def test_visual_comparison_rejects_stale_or_unbound_midi(self):
        before, after = self.render(self.before, 1), self.render(self.after, 1)
        # Even two mutually identical exports are stale if they are not
        # the ones from the renderer job that created the SVG pages.
        for p in (self.a, self.b):
            p.write_bytes(one_note(velocity=53))
        with self.assertRaisesRegex(ValueError, "MIDI"):
            self.compare(before, after)
        self.assertFalse((self.output / "regression.json").exists())
        for p in (self.a, self.b):
            p.write_bytes(one_note())
        self.output = self.root / "unbound"
        path = after / "layout.json"
        manifest = json.loads(path.read_text())
        del manifest["midiSha256"]
        path.write_text(json.dumps(manifest))
        with self.assertRaisesRegex(ValueError, "MIDI"):
            self.compare(before, after)
        self.assertFalse((self.output / "regression.json").exists())

    def test_swapped_exports_fail_even_when_each_midi_has_a_manifest(self):
        self.b.write_bytes(one_note(onset=12))
        before = self.render(self.before, 1, self.a.read_bytes())
        after = self.render(self.after, 1, self.b.read_bytes())
        self.a, self.b = self.b, self.a
        with self.assertRaisesRegex(ValueError, "MIDI"):
            self.compare(before, after)
        self.assertFalse((self.output / "regression.json").exists())


if __name__ == "__main__":
    unittest.main()
