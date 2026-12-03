---
title: Working with MuseScore
summary: MuseScore setup, playback and native score writing outside the Jianpu overlay workflow.
---

# Working with MuseScore

Use the [Jianpu conversion plugin](jianpu-plugin.md) and `python3 tools/harpscore_jianpu.py convert` or `verify` to create and rebuild digits, underlines, octave dots, ⑧, x/X, chord symbols and dynamics. For issues outside known limitations, fix the staff score or the plugin and convert again. This chapter describes work outside the overlay. Test local settings in the installed version.

## Local environment

- Discover the installed app, path, version and available command-line and plugin capabilities. Try uncertain operations once on a copy, save and reopen.
- On macOS, 4.7.5 CLI exports using `-o` or `-j` aborted at shutdown and offscreen lacked a platform plugin. Conversion worked in 4.7.7. Stop repeating a crashing method, keep crash reporting and try the normal application.
- If exports or opens create more processes, check processes and unsaved files. Two Dock icons do not establish two installations.
- During a PDF pause, verify using normal-window screenshots. Compare meaningful musical data independently of ZIP timestamps, internal names and thumbnails. Use the current edition’s first-page render for thumbnails.
- Gray rests, tuplet digits and hidden lines are editing hints controlled by Show Invisible (`Score/showInvisible=0`). Title frames use Show Frames (`Score/showFrames=0`). Pink break marks use Show Formatting (`Score/showUnprintable=0`). Gray lines near pickups use Mark Irregular Measures. Turning hints off retains LayoutBreak, irregular-measure properties, notes and anything printable.

## Playback and pitch

- Use sounding pitches accounting for ottavas, octave clefs and instrument transposition. Check the active Mixer and current playback after save and reopen. Legacy Events durations and GM programs are separate evidence.
- MuseScore’s cross notehead sets DEAD muting on non-percussion staves. See [4.7.5 Note](https://github.com/musescore/MuseScore/blob/v4.7.5/src/engraving/dom/note.cpp). Use Ensemble’s slash noteheads for Chord (A07a). Check each note’s DEAD flag after changing heads and preserve actual source muting. See the [NoteHeadGroup mapping](https://github.com/musescore/MuseScore/blob/v4.7.5/src/engraving/types/typesconv.cpp).
- Configure the double bass 8-below F clef and upper octave reed layer separately under A08a and A08b. Verify under V23. Check whether the sound already contains the octave before adding it.

## Staff layout

- Set stretch from actual attack density in the busiest part. A held note adds no attack. Verify system breaks and page counts in the normal window. Use forced breaks for rendered readability or clearance and leave ordinary spacing in the last system.
- If staff pages have too few systems, test a smaller minimum staff distance in a copy, then adjust vertical distribution separately. Choose system counts by ensemble.
- Old manual Slur and Tie segments can become concave, pointed or misplaced after reflow. Rebuild or reset them for the new systems.
- Earlier dynamics, shorter rests or register changes affect the music and need source checks and reasons. Record local measure numbers, dynamics positions and breaks in the work’s record.

## Write native MSCX

These details were tested locally in 4.7.5 (`museScore version="4.70"`). Open, save and reopen normally and compare the resulting timeline with independent evidence.

- Piano cross-staff notation under N08a uses Chord’s `staffMove` (`1` down, `-1` up), moving the whole chord. Split chords played by both hands into voices first. Keep an empty voice if it is a placeholder. Check beams and stems in the render under V24b.
- Write `KeySig/concertKey`. The old `accidental` form may read back as no accidentals.
- Write Chord/Rest `dots` before `durationType`. Reversing them can show the dot while moving time by the undotted value. A note in the middle of a tie chain needs separate backward and forward `Spanner type="Tie"` elements.
- For tempo-note glyphs, use a `<sym>` child, such as `<text><sym>metNoteQuarterUp</sym> = 80</text>`.
- In `location/fractions`, including a spanner’s next and prev, write numerator and denominator. Use `-2/1` because `-2` reads as `-2/1024`.
- At the start of a bar, write meter, clef and key before any `location` that advances time. Fix corruption or timing warnings before accepting a file.
- Write Measure `<stretch>` for layout stretch. MuseScore removes `<userStretch>` on save.
