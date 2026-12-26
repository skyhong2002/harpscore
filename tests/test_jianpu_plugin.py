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
import zipfile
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
  : c.fn === 'pitchLabels' ? c.bars.map(bar =>
      bar.map(notes => ctx.pitchLabels(notes, c.role, ctx.profileFor(c.meta))))
  : c.fn === 'staff' ? ctx.planStaffMeasure(c.measure, c.role, ctx.DEFAULT_PROFILE)
  : c.fn === 'stretch' ? ctx.measureStretchPlan(c.bars, c.print)
  : c.fn === 'rows' ? ctx.layoutRows(c.ends, c.moves, c.sizes)
  : c.fn === 'reflow' ? ctx.reflowEighths(c.rows)
  : c.fn === 'intervals' ? ctx.quintetIntervals(c.opening, c.reference)
  : c.fn === 'fitGap' ? ctx.fitSystemGap(c.base, c.minimum, c.gap, c.delta, trial =>
      trial > c.limit ? null : c.gap + c.delta - Math.max(16.25, trial + 2))
  : c.fn === 'opening' ? ctx.quintetOpeningTop(c.current, c.reference, c.top, c.bottom)
  : c.fn === 'accidental' ? ctx.accidentalShift(c.mark, c.digit, c.label)
  : c.fn === 'grid' ? ctx.quarterGrid(c.ticks, c.length, c.den)
  : c.fn === 'run' ? ctx.regularRun(c.ticks, c.length)
  : c.fn === 'runFix' ? ctx.runCorrection(c.gaps, c.run, c.beat)
  : c.fn === 'margin' ? ctx.barlineShift(c.left, c.right)
  : c.fn === 'correction' ? ctx.quarterCorrection(c.gaps, c.width, c.stretch, c.uniform)
  : c.fn === 'trim' ? ctx.hairpinTrim(c.box, c.start, c.end, 0.7)
  : c.fn === 'dynamic' ? ctx.chordDynamicSlot(c.box, c.tick, c.names, c.bar, c.ink, c.peers)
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

    def test_pitch_labels_repeat_sharps_on_every_attack_without_cancellations(self):
        sharp = ev(0, 120, "F#5")["notes"]
        natural = ev(0, 120, "F5")["notes"]
        partial = ev(0, 120, "C4", chord=["E5"], tied=["C4"])["notes"]
        self.assertEqual(run_core([{"fn": "pitchLabels", "role": "melody",
                                    "bars": [[sharp, sharp, natural, [], partial], [sharp]]}])[0],
                         [[[{"digit": "4", "mark": "♯", "octave": 0}],
                           [{"digit": "4", "mark": "♯", "octave": 0}],
                           [{"digit": "4", "mark": "", "octave": 0}], [],
                           [{"digit": "3", "mark": "", "octave": 0}]],
                          [[{"digit": "4", "mark": "♯", "octave": 0}]]])

    def test_pitch_labels_use_sounding_pitch_for_flats_and_octave_boundaries(self):
        pitches = "Cb5 B#4 Db5 Eb5 Fb5 E#5 Gb5 G5 Ab5 A5 Bb5 B5 C##5".split()
        bar = [ev(0, 120, p)["notes"] for p in pitches]
        result = run_core([{"fn": "pitchLabels", "role": "melody", "bars": [bar]}])[0][0]
        self.assertEqual([note["mark"] + note["digit"] for note, in result],
                         "7 1 ♯1 ♯2 3 4 ♯4 5 ♯5 6 ♯6 7 2".split())
        self.assertEqual([note["octave"] for note, in result], [-1] + [0] * 12)

    def test_pitch_labels_octave_pairs_bass_and_skipped_roles(self):
        octave = ev(0, 120, "C3", chord=["C4"])["notes"]
        hidden = [dict(octave[0], visible=False)]
        cases = [{"fn": "pitchLabels", "role": role, "meta": {"bass": "C4"},
                  "bars": [[octave, hidden]]} for role in ["bass", "chord", None]]
        result = run_core(cases)
        self.assertEqual(result[0], [[[{"digit": "1", "octave": 0, "mark": ""}], []]])
        self.assertEqual(result[1:], [[[[], []]], [[[], []]]])

    def test_staff_octave_cue_repeats_only_the_upper_sharp(self):
        pair = ev(0, 120, "F#5", chord=["F#4"])["notes"]
        lower = ev(0, 120, "F#4")["notes"]
        other = ev(0, 120, "D5", chord=["F5"])["notes"]
        bar = run_core([{"fn": "pitchLabels", "role": "melody",
                         "bars": [[pair, pair[::-1], lower, other]]}])[0][0]
        self.assertEqual(bar[0], [{"digit": "4", "octave": 0, "mark": "♯"}])
        self.assertEqual(bar[1], bar[0])
        self.assertEqual(bar[2], [{"digit": "4", "octave": -1, "mark": "♯"}])
        self.assertEqual([n["digit"] for n in bar[3]], ["4", "2"])

    def test_pitch_layout_uses_printed_ink_and_staff_bounds(self):
        subprocess.run([NODE, "-e", """
            const fs = require('fs'), assert = require('node:assert/strict');
            const ctx = {}; require('vm').runInNewContext(fs.readFileSync(process.argv[1],'utf8'), ctx);
            const page = {width: 9, height: 3, bits: '000001800000'};
            assert.equal(JSON.stringify(ctx.inkBands({page, px:1}, 7, 9, 0, 3)), '[[1,2]]');
            assert.equal(ctx.inkBands({page, px:1}, 4, 7, 0, 3).length, 0);
            const row = {ink:[{l:4,r:8,t:8,b:10}]};
            const group = [5,9].map(x=>({x,y:10,ceiling:4,bar:1,labels:[{octave:0}]}));
            ctx.placePitchRow(row,group);
            assert.equal(group[0].baseline, group[1].baseline);
            assert.ok(group[0].baseline < -2 && group[0].baseline > -5);
            assert.equal(group[0].shift, 0);
            const tight = [5,6.25,9].map(x=>({x,y:10,ceiling:4,bar:1,labels:[{octave:0}]}));
            tight[1].labels[0].mark = '♭';
            ctx.placePitchRow({ink:[]}, tight);
            assert.ok(tight[1].x + tight[1].shift - 1.1*tight[1].scale > tight[0].x + 0.46);
            const line = [5, 12].map(x=>({x,y:15,ceiling:4,labels:[{octave:1}]}));
            // An ottava dash between attacks should lift the whole line.
            const directions = {ink:[{l:4,r:7,t:4,b:6}, {l:8,r:10,t:11,b:12}]};
            assert.equal(ctx.placePitchLine(directions,line,11.5), true);
            assert.equal(line[0].baseline, line[1].baseline);
            assert.ok(line[0].baseline < -4 && line[0].baseline > -6);
            assert.equal(line[0].scale, 11.5/9);
            line.forEach(e=>e.ceiling=10);
            assert.equal(ctx.placePitchLine(directions,line,11.5), false);
            assert.equal(ctx.placePitchLine({ink:[]},tight,11.5), true);
            assert.ok(tight[0].scale < tight[2].scale);
            assert.equal(tight[0].baseline, tight[2].baseline);
            // Rounding the fitted width back to staff spaces can add one ulp.
            for (const [gap, warning] of [[1.672, false], [1.2, true]]) {
                const pair = [0, gap].map(x=>({x,y:10,ceiling:4,labels:[{octave:0,mark:'♯'}]}));
                assert.equal(ctx.placePitchLine({ink:[]},pair,11.5), true);
                assert.equal(Boolean(pair[1].tight), warning);
            }
        """, str(CORE.with_name("pitch-layout.js"))], check=True)

    def test_player_cues_follow_the_printed_attack_and_clear_the_previous_system(self):
        subprocess.run([NODE, "-e", """
            const fs = require('fs'), assert = require('node:assert/strict');
            const ctx = {}; require('vm').runInNewContext(fs.readFileSync(process.argv[1],'utf8'), ctx);
            const cue = {l:13, r:16, t:8, b:9, tick:5, staff:0, bar:1, cue:true};
            const digit = {l:13, r:14, t:11, b:13, tick:5, staff:0, pitch:'2'};
            const sharp = {...digit, l:12, r:12.7, t:10, b:11.5, pitch:'♯'};
            const title = {l:6, r:20, t:4, b:6, bar:1, staff:0, heading:true};
            const tempo = {...title,l:21,r:27};
            const row = [cue,digit,sharp,title,tempo];
            assert.equal(ctx.fitPlayerCues(row,9).length,0);
            assert.equal(ctx.fitPlayerCues([{...cue,r:25},digit,sharp],4).length,0);
            assert.equal(ctx.fitPlayerCues([cue,{...digit,staff:1}],4).length,0);
            assert.equal(ctx.fitPlayerCues([cue,{...digit,tick:6}],4).length,0);
            for (const obstacle of [{l:7,r:9,t:10,b:16}, {...digit,l:7,r:8,tick:4}])
                assert.equal(ctx.fitPlayerCues([...row,obstacle],4).length,0);
            const edits = ctx.fitPlayerCues(row,4);
            assert.equal(edits.length,3);
            assert.ok(cue.r < sharp.l && cue.t+cue.b===digit.t+digit.b);
            assert.ok(title.b < sharp.t && title.b > 6 && title.t===tempo.t);
            assert.equal(ctx.fitPlayerCues(row,4).length,0);
            assert.equal(ctx.reclaimedSpace([{l:8,r:9,b:title.t-1}],row,edits),0);
            assert.equal(ctx.reclaimedSpace([{l:8,r:9,b:title.t-2}],row,edits),0.75);
        """, str(CORE.with_name("pitch-layout.js"))], check=True)

    def test_instrument_cues_after_opening_rests_share_the_section_heading(self):
        subprocess.run([NODE, "-e", """
            const fs = require('fs'), assert = require('node:assert/strict');
            const ctx = {}; require('vm').runInNewContext(fs.readFileSync(process.argv[1],'utf8'), ctx);
            for (const cue of ['one','two','one · Marimba','Harp','Violins','E. Guitar',
                               'Oboes','Lead · Cello','Reply · Flute','Solo · E. Bass'])
                assert.ok(ctx.isPitchCue(cue),cue);
            for (const other of ['Con moto','Triumphant','Strings attached','Solo','one more','tr.'])
                assert.ok(!ctx.isPitchCue(other),other);
            function layout(earlier) {
                const heading = {l:6,r:20,t:4,b:6,bar:1,staff:0,heading:true};
                const tempo = {...heading,l:21,r:26};
                const cue = {l:19,r:24,t:8,b:9,tick:12,staff:0,bar:3,cue:ctx.isPitchCue('Harp')};
                const attack = {l:19,r:20,t:11,b:13,tick:12,staff:0,pitch:'3'};
                const row = [heading,tempo,cue,attack];
                if (earlier) row.push({...attack,l:7,r:8,tick:6});
                ctx.fitPlayerCues(row,4);
                assert.ok(cue.r < attack.l && cue.t > attack.t);
                assert.equal(heading.t,tempo.t);
                return heading.t;
            }
            assert.ok(layout(false)>4);
            assert.equal(layout(true),4);
        """, str(CORE.with_name("pitch-layout.js"))], check=True)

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

    def test_accidental_clearance_follows_digit_shape_and_size(self):
        def case(label, scale=1, x=0):
            return dict(fn="accidental", label=label,
                        mark=dict(l=-scale - x, r=0.3 * scale - x, b=scale),
                        digit=dict(l=0, t=0, b=2 * scale))
        seven, four, small, clear = run_core([case("7"), case("4"), case("7", 0.6), case("1", x=1)])
        self.assertGreater(seven, four)
        self.assertGreater(four, 0)
        self.assertAlmostEqual(small, seven * 0.6)
        self.assertEqual(clear, 0)
        self.assertAlmostEqual(run_core([case("7", x=seven)])[0], 0)

    def test_complete_quarter_columns_only(self):
        # Shared columns include the rest and sustain anchors made by the planner.
        plan = self.plan([ev(0, 960, "D5"), ev(960, 480)], num=3)
        ticks = [i["tick"] for i in plan["items"] if i["kind"] in ("digit", "dash", "rest")]
        cases = [(ticks, 1440, 4), ([0, 480, 960, 1440], 1920, 4),
                 ([0, 480, 720], 1440, 4), ([0, 480], 1440, 4), (ticks, 1440, 8)]
        self.assertEqual(run_core([dict(fn="grid", ticks=t, length=n, den=d) for t, n, d in cases]),
                         [True, True, False, False, False])

    def test_quarter_feedback_protects_barline_and_stops_at_equal_beats(self):
        def correction(gaps):
            return dict(fn="correction", gaps=gaps, width=18, stretch=1, uniform=True)
        fix, stable, tail, invalid = run_core([correction(gaps) for gaps in
                                               ([3, 5, 7, 3], [3, 6, 6, 3], [3, 4, 4, 7], [0, 6, 6, 6])])
        self.assertGreater(fix["leading"][1], 0)
        self.assertLess(fix["leading"][2], 0)
        self.assertEqual(stable, {"leading": [0, 0, 0], "stretch": 1})
        self.assertGreater(3 + tail["leading"][0], 1)
        self.assertIsNone(invalid)

    def test_quintet_opening_tracks_page_two_and_scales_on_short_scores(self):
        cases = [(28, 61, 12, 232), (29, 66, 12, 232), (28, 0, 12, 232),
                 (28, 0, 15, 265), (70, 61, 12, 232)]
        self.assertEqual(run_core([dict(fn="opening", current=y, reference=ref, top=t, bottom=b)
                                   for y, ref, t, b in cases]), [61, 66, 56, 65, 70])

    def test_opening_matches_all_four_starts_despite_uneven_system_gaps(self):
        deltas = run_core([dict(fn="intervals", opening=[61, 103, 145, 187], reference=ref)
                           for ref in [[61, 106, 151, 196], [61, 101, 143, 186], [61, 103, 145, 187]]])
        self.assertEqual(deltas, [[3, 3, 3], [-2, 0, 1], [0, 0, 0]])

    def test_opening_finds_a_fitting_spacer_after_a_page_spill_and_flat_trials(self):
        # 17 spills. 8.5 and 12.75 leave the justified gap unchanged.
        # 15 fits and gives the required 17 spaces including clearance.
        fit, blocked, reduced = run_core([
            dict(fn="fitGap", base=0, minimum=0, gap=16.25, delta=0.75, limit=15),
            dict(fn="fitGap", base=0, minimum=0, gap=16.25, delta=0.75, limit=14),
            dict(fn="fitGap", base=16, minimum=15.5, gap=18, delta=-1, limit=16)])
        self.assertLessEqual(fit, 15)
        self.assertAlmostEqual(fit, 15, delta=0.005)
        self.assertEqual(blocked, 0)
        self.assertEqual(reduced, 15.5)

    def test_reflow_checks_the_actual_incoming_bars(self):
        dense = dict(count=9, columns=54, eighths=9, width=153, beats=3, bars=[dict(columns=6)] * 9)
        def receiver(width):
            return dict(count=8, columns=24, eighths=0, width=width, beats=3, bars=[dict(columns=3)] * 8)
        # The first receiver inherits two dense bars and loses one regular
        # bar. A single extra quarter-only bar would fit in both cases.
        plans = run_core([dict(fn="reflow", rows=[dense, dense, receiver(width), receiver(160)])
                          for width in [152, 160]])
        self.assertEqual(plans, [[9, 9, 8, 8], [8, 8, 9, 9]])
        # Only the third pair of receivers fits. The first must pass the
        # incoming bars along without increasing its own count.
        rows = [dense, dense] + [receiver(152) for _ in range(3)]
        self.assertEqual(run_core([dict(fn="reflow", rows=rows)]), [[8, 8, 8, 9, 9]])

    def test_reflow_moves_whole_bars_only_when_lighter_rows_have_space(self):
        def row(count, columns, eighths=0, width=160):
            sizes = [6] * eighths + [3] * (count - eighths)
            sizes[0] += columns - sum(sizes)
            return dict(count=count, columns=columns, eighths=eighths, width=width, beats=3,
                        bars=[dict(columns=n) for n in sizes])
        rows = [row(9, 56, 7, 153), row(10, 61, 9), row(8, 24), row(8, 26), row(6, 22)]
        plans = run_core([dict(fn="reflow", rows=group) for group in
                          [rows, rows[:4], [row(9, 54, 9, 180), row(6, 18)],
                           [row(10, 60, 2), row(6, 18)], [rows[0], rows[2], rows[-1]]]])
        self.assertEqual(plans, [[8, 9, 9, 8, 7], [9, 10, 8, 8], [9, 6], [10, 6], [8, 8, 7]])

    def test_regular_beats_before_a_subdivision_and_dense_eighths(self):
        cases = [[0, 480, 960, 1120, 1280], list(range(0, 1440, 240)),
                 [0, 480, 720, 960, 1200], [0, 480, 960], [0, 240, 480, 720, 960]]
        self.assertEqual(run_core([dict(fn="run", ticks=t, length=1440) for t in cases]),
                         [dict(count=3, eighths=False), dict(count=6, eighths=True),
                          None, None, None])

    def test_regular_spacing_uses_nearby_beats_and_reclaims_spare_margin(self):
        quarters, eighths = run_core([
            dict(fn="runFix", gaps=[3, 9, 5, 3, 3, 2], run=dict(count=3, eighths=False), beat=6),
            dict(fn="runFix", gaps=[4, 2, 2, 2, 2, 2, 2], run=dict(count=6, eighths=True), beat=0),
        ])
        self.assertEqual(quarters[0], 0)
        self.assertTrue(6 < 9 + quarters[1] < 9)
        self.assertTrue(5 < 5 + quarters[2] < 6)
        self.assertAlmostEqual(sum(eighths), 0)
        self.assertLess(eighths[0], 0)
        self.assertGreater(eighths[1], 0)
        self.assertGreater(eighths[2], eighths[1])

    def test_barline_balance_centers_both_directions_and_limits_movement(self):
        margins = [(3, 1), (1, 3), (2, 2), (0.5, 0.2), (9, 1)]
        self.assertEqual(run_core([dict(fn="margin", left=l, right=r) for l, r in margins]),
                         [-1, 1, 0, 0, -2.5])

    def test_hairpin_clears_both_endpoints_without_reversing(self):
        def trim(l, r):
            return dict(fn="trim", box=dict(l=l, r=r), start=dict(r=2), end=dict(l=9))
        both, clear, short = run_core([trim(1, 10), trim(3, 8), trim(1, 2)])
        self.assertAlmostEqual(both["left"], 1.7)
        self.assertAlmostEqual(both["right"], 1.7)
        self.assertEqual(clear, {"left": 0, "right": 0})
        self.assertIsNone(short)

    def test_chord_dynamic_respects_onset_both_barlines_and_other_dynamics(self):
        name = dict(tick=480, l=5, r=8, t=2, b=4)
        case = dict(fn="dynamic", box=dict(l=11, r=13, t=3, b=6), tick=480,
                    names=[name], bar=dict(l=0, r=14), ink=[name], peers=[])
        other = dict(tick=240, l=2, r=4, t=4.15, b=6)
        # The neighbouring dynamic is taller than the chord glyph: it
        # intersects the proposed dynamic but not the name's y range.
        left, right, peer, crowded, later, ambiguous = run_core([
            case, dict(case, bar=dict(l=3, r=14)), dict(case, peers=[other]),
            dict(case, peers=[other], bar=dict(l=0, r=11)),
            dict(case, tick=960), dict(case, names=[name, name])])
        self.assertAlmostEqual(left["l"], 2.2)
        self.assertAlmostEqual(left["t"], 1.5)
        self.assertAlmostEqual(right["l"], 8.8)
        self.assertEqual(peer, right)
        self.assertIsNone(crowded)
        self.assertEqual(later["l"], 11)  # preserve the actual onset
        self.assertIsNone(ambiguous)

    def test_chord_dynamic_cannot_leapfrog_a_later_mark_or_touch_an_underline(self):
        name = dict(tick=0, l=1, r=6, t=3, b=5)
        case = dict(fn="dynamic", box=dict(l=1, r=4, t=3, b=6), tick=0,
                    names=[name], bar=dict(l=0, r=14), ink=[name], peers=[])
        self.assertEqual(run_core([
            dict(case, peers=[dict(tick=240, l=4, r=6, t=6, b=8)]),
            dict(case, ink=[name, dict(l=5, r=8, t=2.3, b=2.55)])
        ]), [None, None])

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

    def test_pitch_label_cleanup_leaves_native_text_and_numbered_overlay(self):
        root = ET.fromstring("""<museScore><Score><Staff><Measure><voice>
        <StaffText><color r="1" g="0" b="2" a="255"/><text>5</text></StaffText>
        <StaffText><text>Solo</text></StaffText>
        <StaffText><color r="0" g="0" b="1" a="255"/><text>2</text></StaffText>
        </voice></Measure></Staff></Score></museScore>""")
        self.assertEqual(tool.strip_pitch_labels(root), {"removed": 1})
        self.assertEqual([el.text for el in root.iter("text")], ["Solo", "2"])
        with self.assertRaisesRegex(ValueError, "preserve the staff layout"):
            tool.convert("in.mscz", "out.mscz", layout={"print": True}, pitch_labels=True)

    def test_pitch_ink_restores_automatic_cues_and_respects_subsequent_edits(self):
        root = ET.fromstring("""<museScore><Score><metaTag name="harpscorePitchCueLayout">
        {"text":{"a":[0,-8,true,-4,-3],"b":[0,-7,false,-3,-2]},"gaps":{"m":[12,9]}}
        </metaTag><Staff><Measure><eid>m</eid><vspacerUp>9</vspacerUp><voice>
        <StaffText><eid>a</eid><autoplace>0</autoplace><offset x="-4" y="-3"/></StaffText>
        <StaffText><eid>b</eid><offset x="1" y="-2"/></StaffText>
        </voice></Measure></Staff></Score></museScore>""")
        tool.strip_pitch_labels(root)
        a, b = root.iter("StaffText")
        self.assertEqual(a.find("offset").attrib, {"x": "0", "y": "-8"})
        self.assertIsNone(a.find("autoplace"))
        self.assertEqual(b.find("offset").get("x"), "1")
        self.assertEqual(root.findtext(".//vspacerUp"), "12")

    def test_overlay_only_changes_pass_and_music_changes_fail(self):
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

    def test_restore_missing_mixer_only_for_matching_parts(self):
        def score(path, part, audio=None):
            with zipfile.ZipFile(path, "w") as z:
                z.writestr("score.mscx", f'<museScore><Score><Part id="{part}"/></Score></museScore>')
                z.writestr("META-INF/container.xml", "<container><rootfiles/></container>")
                if audio:
                    z.writestr("audiosettings.json", audio)
            return path

        with tempfile.TemporaryDirectory() as tmp:
            src = score(Path(tmp) / "staff.mscz", 7, b'{"volume": 0.6}')
            dst = score(Path(tmp) / "numbered.mscz", 7)
            self.assertTrue(tool.rewrite_mscz(dst, tool.finish_numbered, src)["audioSettingsRestored"])
            self.assertFalse(tool.rewrite_mscz(dst, tool.finish_numbered, src)["audioSettingsRestored"])
            with zipfile.ZipFile(dst) as z:
                self.assertEqual(z.read("audiosettings.json"), b'{"volume": 0.6}')
                files = ET.fromstring(z.read("META-INF/container.xml")).findall("./rootfiles/rootfile")
                self.assertEqual([f.get("full-path") for f in files], ["audiosettings.json"])
            score(dst, 8)
            self.assertFalse(tool.rewrite_mscz(dst, tool.finish_numbered, src)["audioSettingsRestored"])
            with zipfile.ZipFile(dst) as z:
                self.assertNotIn("audiosettings.json", z.namelist())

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
    @unittest.skipUnless(NODE, "Node is needed to run the QML helpers")
    def test_automatic_margin_insert_downgrade_and_manual_change(self):
        text = (CORE.parent / "HarpScoreJianpu.qml").read_text()
        helper = re.search(r"    function restoreMeasureWidths\(\).*?\n    }", text, re.S).group()
        subprocess.run([NODE, "-e", helper + """
            const assert = require("node:assert/strict"), Segment = {EndBarLine: 1}, spacingOnly = false;
            let curScore;
            function restored(tick, eid, current, saved) {
                const end = {segmentType: 1, leadingSpace: current};
                const tags = {jianpuBarlineSpacing: JSON.stringify({0: saved}),
                    jianpuClearanceMargins: JSON.stringify({original: {tick:0, start:-0.01, end:0.76}})};
                curScore = {firstMeasure: {tick: {ticks:tick}, eid, firstSegment:end},
                    metaTag: key => tags[key], setMetaTag: (key, value) => tags[key] = value};
                restoreMeasureWidths();
                return end.leadingSpace;
            }
            assert.equal(restored(1920, 'original', 0.76, 0.76), 0);
            assert.equal(restored(0, 'inserted', 0.76, 0.76), 0.76);
            assert.equal(restored(0, 'original', 0.148, 0.148), 0);
            assert.equal(restored(0, 'original', 0.42, 0.148), 0.42);
        """], check=True)

    @unittest.skipUnless(NODE, "Node is needed to run the QML helpers")
    def test_cross_system_octave_trims_only_lead_in_and_refreshes_layout(self):
        text = (CORE.parent / "HarpScoreJianpu.qml").read_text()
        helpers = [re.search(r"    function " + name + r"\(.*?\n    }", text, re.S).group()
                   for name in ("measureNumberBox", "systemNumbers", "raiseOctaveLines")]
        subprocess.run([NODE, "-e", "\n".join(helpers) + """
            const assert = require("node:assert/strict"), report = {};
            const Element = {STAFF_TEXT: 1}, Qt = {point: (x, y) => ({x, y})};
            const plainText = x => x, frac = x => x, warn = w => {throw Error(w);};
            const label = {visible: true, bbox: {width:3}, l:10, r:13, t:2, b:4};
            const numberedChords = [], inkTexts = [0, 480].map(tick => ({
                key: "0:" + tick, kind:"digit", el: {type:1, text:"5", visible:true,
                    parent:{tick}, l:13.5, r:14.5, t:4.5, b:6}
            }));
            const segs = [0,1].map(() => ({l:11, r:40, t:3, b:3.1,
                offset: Qt.point(0,0), userOff2: Qt.point(0,0)}));
            const createdLines = [{kind:"octave", staffIdx:0, startTick:0,
                                   endTick:960, line:{spannerSegments:segs}}];
            const inkBox = el => ({...el, l: el.l + (el.offset?.x || 0)});
            let active;
            const musicSystems = () => active = [0,480].map(ticks => ({
                firstMeasure:{tick:{ticks},measureNumber: () => label}, lastMeasure:{tick:{ticks}}
            }));
            const curScore = {doLayout() { active.forEach(s => {s.firstMeasure=null;}); }};
            raiseOctaveLines();
            assert.equal(report.octaveStartsTrimmed, 1);
            assert.equal(segs[0].offset.x, 0);
            assert.ok(inkBox(segs[1]).l > label.r && inkBox(segs[1]).l < 14);
            assert.equal(segs[1].offset.x + segs[1].userOff2.x, 0);
            assert.equal(measureNumberBox(null, 0), null);
            assert.equal(segs[0].offset.y, 0); // no lifting the initial octave symbol
            const later = {tick:{ticks:720},measureNumber: () => label};
            const start = {tick:{ticks:480},nextMeasure:later};
            assert.deepEqual(systemNumbers({firstMeasure:start, lastMeasure:later}, 0),
                             [{tick:720,box:inkBox(label)}]);
        """], check=True)

    @unittest.skipUnless(NODE, "Node is needed to run the QML helpers")
    def test_grace_groups_move_as_units_and_clear_the_main_accidental(self):
        text = (CORE.parent / "HarpScoreJianpu.qml").read_text()
        helper = re.search(r"    function separateGraces\(\).*?\n    }", text, re.S).group()
        subprocess.run([NODE, "-e", helper + """
            const assert = require("node:assert/strict"), report = {};
            const Qt = {point: (x, y) => ({x, y})}, curScore = {doLayout() {}}, frac = x => x;
            const inkBox = el => ({l: el.offset.x, r: el.offset.x + el.w});
            const mark = (kind, x, w, key = "1:0") => ({kind, key, tick: 10,
                el: {offset: Qt.point(x, 2), parent: {tick: 10}, w, fontSize: 7}});
            const inkTexts = [mark("digit", 7, 1.5), mark("accidental", 6, 0.8),
                mark("grace", 5, 0.95), mark("graceOctaveDot", 5.25, 0.2),
                mark("graceAccidental", 5.3, 0.6), mark("grace", 6, 0.95),
                mark("digit", 4, 2, "2:0")];
            const offsets = () => inkTexts.map(item => item.el.offset.x);
            separateGraces();
            const xs = offsets();
            assert.equal(report.gracesSeparated, 2);
            assert.ok(xs[2] + 0.95 < xs[4] && xs[5] + 0.95 < xs[1]);
            assert.ok(Math.abs(xs[3] - xs[2] - 0.25) < 1e-6);
            assert.ok(Math.abs(xs[5] - xs[4] - 0.7) < 1e-6);
            assert.deepEqual([xs[0], xs[1], xs[6]], [7, 6, 4]);
            separateGraces();
            assert.deepEqual(offsets(), xs);
        """], check=True)

    @unittest.skipUnless(NODE, "Node is needed to run the QML helpers")
    def test_tuplets_clear_staccato_after_rebase_without_overwriting_manual_endpoints(self):
        text = (CORE.parent / "HarpScoreJianpu.qml").read_text()
        helper = re.search(r"    function clearTuplets\(\).*?\n    }", text, re.S).group()
        subprocess.run([NODE, "-e", helper + """
            const assert = require("node:assert/strict"), report = {}, warnings = [], Element = {STAFF_TEXT: 1};
            const Qt = {point: (x, y) => ({x, y})}, frac = x => x, warn = w => warnings.push(w);
            const bar = {tick: {ticks: 0}}, parent = {tick: 160, parent: bar};
            const t = {visible:true, p1: Qt.point(0,0), p2: Qt.point(0,0), l:0, r:5, b:3};
            const manual = {...t, eid:"custom", p1: Qt.point(0.4,0), l:8, r:12};
            const staccato = {visible:true, l:2, r:3, t:2};
            const inkTexts = [{key:"1:0", kind:"octaveDot", el:{l:10, r:11, t:1}}];
            const numberedChords = [t,t,manual].map(tuplet => ({
                staffIdx:1, staccato, chord:{tuplet, track:4, parent, articulations:[]}}));
            const inkBox = el => el;
            const meta = {};
            const curScore = {doLayout() { t.b = 4.1 + t.p1.y; },
                metaTag: key => meta[key], setMetaTag: (key, value) => {meta[key] = value;}};
            clearTuplets();
            assert.equal(report.tupletsRaised, 1);
            assert.ok(t.b < staccato.t);
            assert.deepEqual(t.p1, t.p2);
            assert.equal(warnings.length, 1);
            assert.deepEqual(manual.p1, {x:0.4, y:0});
            assert.deepEqual(manual.p2, {x:0, y:0});
            // The first import has only a track/tick. Assign the stable
            // ID on save, add taller ink, then insert a measure.
            t.eid = "assigned";
            staccato.t = -1;
            clearTuplets();
            assert.ok(t.b < -1);
            parent.tick += 1920;
            staccato.t = -3;
            clearTuplets();
            assert.ok(t.b < -3);
            t.p2.x += 0.25;
            const keep = JSON.stringify([t.p1, t.p2]);
            staccato.t = -5;
            clearTuplets();
            assert.equal(JSON.stringify([t.p1, t.p2]), keep);
            assert.equal(report.tupletsRaised, 0);
        """], check=True)

    @unittest.skipUnless(NODE, "Node is needed to run the QML helpers")
    def test_chord_offsets_follow_ids_and_respect_manual_positions(self):
        text = (CORE.parent / "HarpScoreJianpu.qml").read_text()
        helpers = [re.search(r"    function " + name + r"\(.*?\n    }", text, re.S).group()
                   for name in ("chordDynamicKey", "manualChordDynamic", "chordRowInk")]
        subprocess.run([NODE, "-e", "\n".join(helpers) + """
            const assert = require("node:assert/strict");
            const Placement = {BELOW: 1};
            const el = {eid: "original", track: 4, parent: {tick: 1920},
                        offset: {x: -1.4, y: 3.75}, placement: 1, autoplace: false};
            const saved = {original: [-1.4, 3.750001]};
            assert.equal(manualChordDynamic(el, saved), false);
            assert.equal(manualChordDynamic(el, {}), true); // legacy edition
            assert.equal(manualChordDynamic({...el, eid: "inserted"}, saved), true);
            assert.equal(manualChordDynamic({...el, autoplace: true}, saved), true);
            assert.equal(manualChordDynamic({...el, autoplace: true, offset:{x:0, y:0}}, {original:"manual"}), false);
            assert.equal(manualChordDynamic({...el, offset: {x: -1.4, y: 4}}, saved), true);
            assert.equal(manualChordDynamic(el, {"4:1920": [-1.4, 3.75]}), false);
            assert.equal(manualChordDynamic(el, {"8:1920": [-1.4, 3.75]}), true);
            assert.equal(manualChordDynamic(el, {"4:0": [-1.4, 3.75]}), true);
            const inkBox = e => e.box;
            const d = {el, key: "1:1920", measure: {box: {l: 30, r: 50},
                       prevMeasure: {tick: {ticks: 0}, box: {r: 30}},
                       nextMeasure: {tick: {ticks: 3840}, box: {l: 50}}}};
            const byKey = {"1:0": [{visible: true, box: "prev"}],
                           "1:1920": [{visible: false}, {visible: true, box: "this"}],
                           "2:1920": [{visible: true, box: "other staff"}],
                           "1:3840": [{visible: true, box: "next"}]};
            assert.deepEqual(chordRowInk(d, byKey), ["this", "prev", "next"]);
            d.measure.nextMeasure.box.l = 10; // next system
            assert.deepEqual(chordRowInk(d, byKey), ["this", "prev"]);
        """], check=True)

    @unittest.skipUnless(NODE, "Node is needed to run the QML helpers")
    def test_rebuild_restores_only_matching_endpoints_and_automatic_spacers(self):
        text = (CORE.parent / "HarpScoreJianpu.qml").read_text()
        helpers = [re.search(r"    function " + name + r"\(\).*?\n    }", text, re.S).group()
                   for name in ("restoreHairpinTrims", "restoreSystemGaps")]
        subprocess.run([NODE, "-e", "\n".join(helpers) + """
            const assert = require("node:assert/strict");
            const Qt = {point: (x, y) => ({x, y})}, Element = {HAIRPIN: 1};
            const parts = [0, 1, 2].map(() => ({offset: Qt.point(2, 3), userOff2: Qt.point(-2, 4)}));
            const tags = {jianpuHairpinTrims: {"lineA": [[1, -1, 2, -2, true, 2]]},
                          jianpuSystemGaps: {a: [null, 15], b: [9, 15], c: [null, 15]}};
            // A new measure and hairpin occupy the original tick. The
            // previous objects moved one measure and retained their EIDs.
            const gaps = [15, 15, 15, 17].map(space => ({space}));
            const inserted = {offset: Qt.point(2, 3), userOff2: Qt.point(-2, 4)};
            const removeElement = spacer => { spacer.removed = true; };
            const curScore = {
                spanners: [
                    {type: 1, eid: "new", track: 4, spannerTick: {ticks: 0}, spannerSegments: [inserted]},
                    {type: 1, eid: "lineA", track: 4, spannerTick: {ticks: 1440}, spannerSegments: parts}
                ],
                metaTag: key => JSON.stringify(tags[key]), setMetaTag: (key, value) => {tags[key] = value;},
                firstMeasure: gaps.reduceRight((nextMeasure, gap, i) => ({
                    nextMeasure, eid: ["new", "a", "b", "c"][i], tick: {ticks: 1440 * i}, vspacerUp: () => gap
                }), null)
            };
            restoreHairpinTrims();
            restoreSystemGaps();
            assert.deepEqual(parts.map(p => [p.offset.x, p.userOff2.x]), [[2, -2], [2, -2], [1, -1]]);
            assert.deepEqual([inserted.offset.x, inserted.userOff2.x], [2, -2]);
            assert.deepEqual(gaps, [{space: 15}, {space: 15, removed: true}, {space: 9}, {space: 17}]);
            // A new break reused index 1 as a middle segment.
            tags.jianpuHairpinTrims = {"lineA": [[0, 0, 2, -2, true, 1]]};
            restoreHairpinTrims();
            assert.deepEqual(parts.map(p => [p.offset.x, p.userOff2.x]), [[2, -2], [0, 0], [1, -1]]);
        """], check=True)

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
            if qml.name == "HarpScoreBamboo.qml":
                self.assertIn("bamboo_sound.py", text)
                continue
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
        # Add room after collision handling and pagination, never a second
        # time on rebuild. Revert optional padding on pages that overflow.
        run = text[text.index("onRun: {"):]
        self.assertRegex(run, r"if \(autoQuintet && !rebuild\) \{\s*paginateQuintet\(\);\s*padQuintetStaves\(\);")
        padding = text[text.index("function padQuintetStaves()"):text.index("function alignQuintetOpening()")]
        self.assertLess(run.index("padQuintetStaves();"), run.index("alignQuintetOpening();"))
        page = json.loads((ROOT / "profiles/fixed-c.json").read_text())["page"]
        self.assertEqual(page["quintet_first_page_systems_target"], 4)
        self.assertEqual(page["quintet_full_page_systems_target"], 5)
        self.assertIn("widenNumberedStaffGap(system, staff, 0.4, cursor)", padding)
        self.assertIn("fitStaffPadding(pages, gaps)", padding)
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
        # Staff text can overlap a tempo without touching the rehearsal
        # frame. Recheck both after disabling autoplace and laying out.
        self.assertIn("if (el.type === Element.STAFF_TEXT && !isOverlay(el)) return 2;", text)
        labels = text[text.index("var lifted = 0, staffLabels"):text.index("var cursor = curScore.newCursor(), widened")]
        self.assertIn("return o.type === Element.TEMPO_TEXT || o.type === Element.REHEARSAL_MARK;", labels)
        self.assertIn("staffLabels.push({el: el, marks: marks});", labels)
        self.assertLess(labels.index("el.autoplace = false;"), labels.index("curScore.doLayout("))
        self.assertLess(labels.index("curScore.doLayout("), labels.index("staffLabels.forEach("))
        self.assertIn("item.marks.forEach(", labels[labels.index("staffLabels.forEach("):])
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



class StoredTagTests(unittest.TestCase):
    @unittest.skipUnless(NODE, "Node is needed to run the QML helpers")
    def test_rebuild_compares_engraving_and_checks_measure_identity(self):
        text = (CORE.parent / "HarpScoreJianpu.qml").read_text()
        helpers = [re.search(r"    function " + name + r"\(.*?\n    }", text, re.S).group()
                   for name in ("scoreState", "staffTypeChange", "spacingValues", "printValues", "prepareLayout")]
        subprocess.run([NODE, "-e", "\n".join(helpers) + """
            const assert = require("node:assert/strict"), Element = {VBOX: 1};
            const seg = {annotations: [], elementAt() {}, leadingSpace: 0};
            const frame = {type: 1, elements: [], bottomGap: 0};
            const first = {no: 0, tick:{ticks:0}, ticks:{ticks:480}, prev:frame, elements:[],
                           vspacerUp() {}, vspacerDown() {}, firstSegment:seg};
            const staff = {staffUserdist:0}, style = {value(key) {return this[key] ?? 0}};
            const curScore = {nstaves:1, firstMeasure:first, staves:[staff], spanners:[], parts:[],
                              style, doLayout() {}, metaTag() {return ""}};
            const readTags = () => [], before = scoreState();
            assert.ok(before);
            for (const [obj, key] of [[seg,"leadingSpace"], [frame,"bottomGap"],
                                     [staff,"staffUserdist"], [style,"minNoteDistance"]]) {
                obj[key] = 1;
                assert.notEqual(scoreState(), before, key);
                obj[key] = 0;
            }
            const printLayout = false, frac = x => x, musicSystems = () => [{lastMeasure:first}];
            first.nextMeasure = {no:0, tick:{ticks:480}};
            const Core = {layoutRows() {throw Error("reached planner")}};
            const move = tick => prepareLayout({moves:[[1,1]], measureTick:tick}, false, true);
            assert.throws(() => move(0), /another measure/);
            assert.throws(() => move(480), /reached planner/);
        """], check=True)

    def test_a_cancelled_rebuild_restores_every_tag_the_plugin_uses(self):
        # MuseScore keeps tags outside the undo history. One missing here would be
        # lost after a stopped rebuild while the dialog says nothing changed.
        source = (Path(__file__).resolve().parents[1] / "plugins/HarpScore/HarpScoreJianpu.qml").read_text()
        listed = source[source.index("readonly property var scoreTags"):]
        listed = listed[:listed.index("]")]
        used = set(re.findall(r'"(jianpu[A-Z]\w+)"', source))
        self.assertEqual(set(re.findall(r'"(jianpu[A-Z]\w+)"', listed)), used)


if __name__ == "__main__":
    unittest.main()
