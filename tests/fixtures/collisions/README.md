# Rendered Jianpu regression cases

These original MIT test scores isolate engraving and MIDI behaviors. They contain synthetic events only. Use them alongside complete scores to test MuseScore Studio 4.7.7 with Avenir Next. Keep generated scores, images and MIDI outside the checkout.

From the repository root, choose a fresh output directory for each run.

```sh
work=$(mktemp -d)
for score in dense reproducible ornaments graces rests fermatas
do
    python3 tools/harpscore_jianpu.py inspect "tests/fixtures/collisions/$score.mscx" "$work/$score" --rebuild || break
done
```

Read the offline index in each output directory, then compare the before and after images. A successful run can still report issues. Confirm native events and MIDI match, including the pitches of ornament auxiliaries.

| Input | What to check |
| --- | --- |
| clearance.mscx | In the first measure of staff 1, 4/4 overlaps the octave symbol. Check that the inspector clears it, saves the initial crop and keeps the corrected meter fixed across two rebuilds. Compare each trial to its own first conversion. Only the meter may move. In Studio 4.7.7 the first quintet rebuild recentres 15 continuation dashes by about 0.34 sp, including on plugin 0.3.3. The first and second rebuild must agree on every mark. Adding default rit. yields three contacts and the meter and text clear together. A custom rit. offset must survive the trial and the next rebuild. Replacing the lower four chords with whole-measure rests leaves four zeros against the barline. The trial must then retain all five original pairs for review. In a separate placement test, apply two distinct automatic barline margins to fresh copies. After prepending a measure and rebuilding, both must converge to the same spacing. |
| dense.mscx | The first system has a triplet above chromatic notes and sixteenth-note Chord labels with accidentals. In the second system the tie resumes above the octave dot. Separate strokes, adjacent labels and a chord symbol’s internal glyphs should give zero overlapping pairs. |
| reproducible.mscx | On plugin 0.3.1, the first two triplets cross octave dots in bar 1 and four dynamics pile up in bar 3. The analyzer reports 12 pairs in three clusters. On fresh conversion with the correction, both brackets clear the dots and all four dynamics remain readable. Check any warnings for dynamics moved below the labels. The short curves at the line breaks should remain distinct. |
| graces.mscx | Two small 1s before a flat remain distinct. The octave-dot alignment pass must not treat the successive attacks as a stacked chord. |
| fermatas.mscx | Default fermatas clear the digits in bar 1, the ⑧ symbol and the dashed line in bar 2 without changing the played pauses. A segment anchor at the end of the score can insert a tempo reset one tick before the end even when the played notes match. Check the complete MIDI bytes and the visible endpoint across a system break and rebuild. |
| rests.mscx | After saving in Studio, a display copy of the multimeasure rest contains linked copies of the tempo and rehearsal mark. Count the underlying measures and tempo once. |
| ornaments.mscx | At 480 ticks per quarter, the first ornament plays pitch 74 at tick 60. The second alternates 67 with 69, followed by a plain 67. Pinning all hidden anchors to line zero on 4.7.7 can replace the auxiliary pitches with 79 even if written pitches match. That change must fail the comparison. |

To reproduce the old visual failures, first convert the synthetic input using an isolated copy of the baseline plugin. Inspect its saved Jianpu with the current inspection command **without** rebuilding. Compare against a fresh conversion from the same staff source. A rebuild of an old numbered edition can preserve earlier manual offsets.

For an automated acceptance run from the checkout, use `python3 scripts/check_jianpu_render.py "$work/acceptance"`. This requires the renderer and fonts above. It checks native events and MIDI on all seven fixtures, compares the initial layout with two rebuilds, raises the second triplet after a pitch edit, and moves the second segment of a native slur on a separate test copy. The positive case must locate a crossing on page 1, staff 1, measure 3 and produce a crop. Review the resulting pages and warnings even when the command succeeds.
