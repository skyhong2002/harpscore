---
title: Source and instrumentation checks
summary: Verify the original source, the transcription and changes in instrumentation separately.
---

# Checking re-engraved scores and editions for different ensembles

## Keep source and intermediate data separate

S01 · Record the source edition, page, part and mapping from printed to native measure numbers. Pickups can make the numbering differ by one. Hash the scan, transcription table, native score and render independently. Agreement between a table and MuseScore or MIDI shows conversion consistency. Verify the original reading separately.

S02 · Read the original scan or score directly. Check notehead positions, accidentals, clefs, key signatures, ties, rests and ornaments on every page and in every part. Mark uncertainties first. Another setting can help locate discrepancies, while the designated source determines the reading. Authorized changes to line breaks, pagination and legibility do not authorize rewriting the music.

## Compare different instrumentations

S03 · Before comparing, align pickups, tempo, meter, sections, repeats, transposing instruments, octave clefs and ottavas. Pitches can vary because of inversions, inner voices, handoffs, omissions or genuine arranging choices. A quartet should not automatically determine a sextet. Distinguish confirmed transcription errors, genuine arranging differences and unresolved source readings.

S04 · Represent durations as comparable rational numbers and retain part, voice and grace-note identity. Keep repeated unisons at the same onset when using maps or sets. Distinguish text spellings, written pitches, transposed sounding pitches and chord quality. For example, aliases for diminished sevenths or augmented chords do not imply a change in harmony.

S05 · Version diffs help locate discrepancies. Comparing pitch only where rhythms match may miss an error at a tie ending if one edition uses a half rest and the other uses two quarter rests. Follow the complete tie chain to its actual attack and release. Verify equal pitch at both ends and no attack at an intervening barline. Complete the source check for the designated part afterward.

## Verify in three passes

S06 · First read the source. List confirmed corrections by part, measure, beat, before and after pitch and duration, accidental state and source location. Second, correct native data using stable event identities. Confirm that the musical diff contains only approved changes and rebuild the Jianpu overlay. Third, save and reopen in the normal MuseScore application. Inspect rendered glyphs, curves and system breaks page by page and at high magnification. Independent agents can cover separate passes if their evidence is identified. Multiple program reports cannot substitute for repeated readings of the source.

S07 · After changing pitch or TPC, check explicit Accidental objects and accidental carry within the bar. Changing sounding pitch alone can leave an incorrect accidental glyph. Handle written naturals, courtesy accidentals and barline resets by context before removing forced accidentals.

S08 · Keep scans, third-party editable scores and audio within their authorized access scope. Public HarpScore materials contain reusable methods, optional preferences and minimal permitted examples. Preserve the source’s copyright notices and arranger credits when re-engraving.

S09 · With a warped or tilted scan, locate each notehead relative to the five staff lines at its own position. Read the note name and octave before applying key signature, local accidentals and clef. E and B remain flat under an applicable flat key signature unless explicitly canceled. Check repeated passages individually. When the user identifies a passage, reopen the original image and the new version at that location. An earlier all-clear report or matching table cannot replace the new check.

S10 · An automatically generated or forced natural in the new score does not establish what the original scan says. After correcting a reading, update note name, accidental, octave, MIDI pitch and Jianpu display in the active transcription data. Changing one field can allow the error to return on rebuild. Retain the old record with superseded positions and the active version identified. Save an immutable pre-change copy for comparison.

S11 · Check accidentals explicitly printed in the original Jianpu separately from sounding pitches. An unmarked recurrence in the bar may inherit an accidental, and a tie can carry an altered pitch across a barline. Verify the overlay against the printed digits, explicit accidentals and octave dots. Derive playback from the key, accidental carry and ties. Do not force the layers to look identical by printing extra accidentals or changing pitch. Record circled octave or third indications by span and by how they were expanded for playback. A correct primary note and mark alone do not verify double-stop playback. If the direction of the extra note is unclear, keep the original note and mark while confirming the intended playable note pair with the performer.

S12 · After direction is confirmed, preserve the source transcription and record the authorized sounding expansion separately. Record the source hash, part, bar and beat, whether the end of the range is inclusive, original and added notes and the user’s decision. Derive circled thirds from the confirmed scale interval and playable simultaneous notes. Avoid a blanket shift of three or four semitones. A circled octave differs from a transposing ottava. Added notes follow the original onset, duration, velocity and complete tie chain. If a boundary crosses a tie, resolve the chain without introducing an unintended attack. Check that all original notes remain, that the diff consists exactly of authorized additions and that the staff and Jianpu editions have equal sounding pitch multisets. This is a musical change.

## Use harmony to locate possible errors

S13 · A pitch outside the chord is a candidate for inspection. Confirm when the chord takes effect and whether the note carries over from the previous harmony. Start with long notes, strong beats and anomalous differences in recurring passages. Consider passing tones, suspensions, appoggiaturas, extensions, modulation, inner voices and a possible mistranscribed chord symbol. Never quantize or snap a nonchord pitch to the nearest chord tone.

S14 · Read the original scan at the candidate’s part, bar and beat, including surrounding notes, the local staff lines, key signature and accidentals. Record whether it confirms a transcription error, confirms a plausible nonchord note, or remains unresolved. Change pitch only when supported by the source or explicit authorization. If the scan confirms the note but its harmonic role remains unclear, retain it and flag the uncertainty. A confirmed error in one part does not implicate the other parts in the bar. After correcting, check native sounding pitch, staff notation and the Jianpu overlay under S06 and S07.

## Incomplete tuplets and hidden rests

S15 · When printed tuplet brackets, note values and meter disagree, record the printed notation, literal duration and possible performance interpretation separately. Compare simultaneous parts and repeated passages. Ask the performer about cases such as nested tuplets as needed. Do not silently insert hidden rests or lengthen a bar to make the software accept an incomplete tuplet and then call it source-consistent. For existing files with that treatment, keep the baseline and list every added interval, affected part and cumulative timing offset. After an approved fix, check visible notation, sounding time and neighboring bar alignment in both editions. Matching images or matching editions do not validate the extra time.

## Bridge historical records and the active score

S16 · Matching source tables and active scores show agreement between those files. Preserve the source image version, scope and uncertain readings separately. For discrepancies, compare immutable copies from before and after user edits. Identify approved corrections, pre-existing manual changes, conversion errors and unclassified items before using any older table. A new image with the same title, instrumentation and bar count may be another arrangement. When rhythm, register or octave differs across several parts, establish the edition before calling the differences errors.

S17 · Keep staff, voice, measure and rational time when comparing rests. For comparisons, merge adjacent rest intervals only in the same voice. An unpitched chord-harmonica rhythm event is still an event. List visibility, duration and correspondence to the main rhythm for extra rests in hidden playback voices. Classify a voice as auxiliary only after confirming it has no sounding events for the full bar or all event onsets, durations and types match the main voice. Still verify timing and sounding events across the piece and account for hidden rests.

S18 · Compare dynamics, tempo text and lines as timed data. Read complete rendered text, including nested italics. Tremolos or ornaments attached to notes inherit those notes’ timing and should not be called missing solely because a parser indexes only top-level nodes. Check both endpoints of hairpins and trills and document inferences when converting horizontal positions to beats. Visually verify the glyphs separately.

S19 · Verify chord symbols, source rhythms, sounding reed pitches and playable physical voicings separately. Use multisets to preserve octave reeds and unisons. Pitch count and octave intervals alone do not establish inversion. The printed dim symbol does not automatically mean dim7 on the instrument chart. A diminished triad from an older draft can fit the harmony without matching the real instrument. If the specified instrument chart omits the chord, retain the current reading, list the musical difference and confirm how to play it.
