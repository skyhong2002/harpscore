---
title: Verification and delivery
summary: Check the music, rendered pages and delivery evidence. Build the Jianpu overlay with the plugin.
---

# What counts as complete

## Musical verification

V01 · Compare form, melody, harmony, countermelody, bass, opening rhythms and coda section by section against the specified reference. Check each source part, including both ends of ties. Agreement between the table and the native notes only verifies the conversion. Classify differences between ensembles under [Source and instrumentation checks](source-verification.md). Familiarity by ear alone does not establish completeness.

V02 · Check duration in every bar and part. Account for ornaments, ties, pickups and rests. For layout-only work, sounding pitch, onset, duration and velocity must be identical before and after.

V03 · Verify playability against actual instrument ranges and playing levels. Confirm that phrases survive handoffs and that accompaniment takes over suitable material removed from simplified parts.

## Visual verification

V04 · Inspect the opening page, ordinary full pages, densest passages and last page. The [Jianpu conversion plugin](../engraving/jianpu-plugin.md) positions rhythm underlines, accidentals, dots, x/X/0, ties, dynamics and chord symbols. Review all final pages under V22. Zoom in on dense chord symbols and adjacent dynamics, anomalously wide measures, dotted rests, and zeros and dashes near barlines.

V04a · The Jianpu plugin centers staccato and accents under J08a. Zoom in on accidentals, doubles and dense passages. Verify that the digits, octave dots and small x or accents share a glyph centerline and that marks clear the highest digit or octave dot.

V04b · The plugin measures and places ties and slurs above the digits segment by segment under J21. Zoom in on endpoints, short intervals, continuations, stacked pitches and clearance around meter, ⑧ lines and neighboring parts. In the skyhong profile, the arch’s center is higher than its ends. Review staff curves and manually added slurs at their corresponding positions.

V04c · The plugin sets every segment of system-crossing curves (J29). After rebreaking systems, inspect short continuations at the left edge. They must remain above the digits and distinguishable from later curves.

V04d · The plugin handles alignment, gaps and ⑧ spans under J30. Check the curve separately under V04b and record all four results independently.

V05 · Inspect opening and closing measure widths, system opening barlines, vertical alignment across parts, rehearsal letters, headers and page counts. The MuseScore thumbnail must come from the actual edition’s first-page render.

V06 · Inspect actual line segments and glyph boundaries even when XML checks pass. Use a new render for a new version. A normal MuseScore screenshot is valid rendering evidence. If export is paused, verify the local score by saving, reopening and viewing the edition, then record the hash and passage positions.

## Playback and delivery

V07 · Open the score in the normal MuseScore window and play representative passages. Check attacks, balance and timbre. Match the playable file to the version heard. Distinguish player operation, MIDI comparison, waveform measurements and actual listening. Report listening only if audio could be heard. Respect user pauses on audio export.

V08 · Distinguish file existence, successful process exit, score opening, correct rendering and publication. Stop and diagnose failed exports even if a file exists.

V09 · Before delivery, check the edition inventory, hashes, instrumentation and names. Retain editable masters. Produce separate parts only on request and respect any pause on PDF export.

V10 · List representative pickups and following arrivals and verify each stays with one player. Check that non-leading parts contain actual inner voices or fills. Keep every sounding double-stop note in native playback. Write both pitches in staff notation and generate stacks or ⑧ in Jianpu with J16–J20. Report hole, breath and slide feasibility separately from a player’s tryout.

V11 · For piano with multiple voices, recalculate time and ties per staff and voice. Keep unisons in different voices distinct in the source index. For solo with piano, verify the complete melody and the disposition of every accompaniment note under the recorded adaptation. Compare sounding events in all voices in staff and Jianpu editions using `python3 tools/harpscore_jianpu.py verify`.

V12 · Verify octaves and timbre with performed pitches after clef shifts, ottavas and instrument transposition. MSCX Note.pitch alone is insufficient. Compare the four positions and their octave reeds for chord harmonica as a multiset, retaining unisons, onsets, releases and grace notes. Save and reopen in the normal window to confirm the active sound resources. GM names, inactive legacy settings or options merely present in a file do not establish current playback.

V13 · Show the same part and passage from the original and the new edition when verifying transcription. Record direct source reading, native musical diff and rendered checks separately. Rebuild Jianpu with the plugin after pitch edits. When a concrete error invalidates an older report, retain it and state which corrections superseded it. Hidden editing hints, correct glyphs and correct sounding events each require evidence.

V14 · After tightening spacing or changing system breaks, check actual pagination throughout. Zoom in on triplets, continuing ties, dashed octave lines and hairpins. Keep separate evidence for source passages, complete music data before and after, and the rendered score after normal save and reopen. State any sampling limits in source checks. Inspecting every layout page or finding identical native events does not establish complete source fidelity.

V15 · Use the [engraving diagnostics workflow](../engraving/engraving-diagnostics.md) for staff collisions and anomalously wide bars. Let the plugin address Jianpu collisions first and verify under V22 after revision. Geometry locates candidates. Compare measure widths in similar content, meter and instrumentation. Preserve all musical events, save and reopen, scan every page and inspect dense passages and continuations at 100% or higher.

V16 · For complete timing checks, account for actual bar lengths, hidden rests and absolute onsets across barlines. Look especially at incomplete tuplets, pickups and bars exceeding the meter. Check representative passages in the normal player separately from native parsing. Use plugin `verify` between staff and Jianpu. Elsewhere compare complete performed-pitch multisets first, then classify remaining properties separately. Keep velocity, sounding durations, tie endpoints and ornaments in scope, and account for unclassified differences.

V17 · Check the chord part against the source and form section by section. It may carry drum-like pulse, syncopations and fills or repeated string rhythms. Avoid fixed offbeats or scattered chords throughout, and preserve purposeful space. A drum-like function does not imply swing. Label new rhythms as adaptations and verify harmony timing, physical chords and breath.

V18 · Normally use full eighths, quarters or dotted values to the next attack or actual release. Reserve sixteenth-plus-rest patterns for genuinely subdivided passages or intentional detachment. Save and reopen, then compare augmentation dots, rests and MIDI attack and release. Dots on screen do not establish correct sounding duration.

V18a · Inspect rendered sixteenths, both stem directions, dotted notes and long values in Chord at high zoom. Stems must touch the slash tip or the side corner of the diamond without a gap. Compare the first and last measures of each system and their page numbers. Check symbol and dynamic clearance. Retain every reed and compare MIDI events after reopening.

V19 · Check that the chord part sounds, is distinguishable in the ensemble and has contrasting accents. Verify the loaded patch, mute/solo, level and all reeds. Compare ordinary beats, light attacks and selected accents in a phrase. Avoid raising the entire part or giving all notes similar intensity. Visible accents must correspond to playback. Compare ordinary notes around accents and solo versus ensemble playback as needed. MIDI velocity and waveform strength are technical evidence. Listen separately and avoid universal thresholds across patches.

V20 · Keep text that informs playing decisions. Use notation for ordinary reading instructions such as playing lightly except for accents. Keep verification rules, playback setup, production steps and review results in external records. Retain necessary special techniques and explicit source directions. After removing redundant text, verify notes, dynamics and playback.

V21 · In the skyhong profile, record actual system starts and counts for each page. Set aside first pages and incomplete finals before checking that ordinary pages meet the edition’s chosen uniform count. Fewer total pages alone do not establish success. A mixture of three- and four-system ordinary pages needs rendered evidence of exceptional space needs on the specific pages. Revise staff spacing, system spacing and page breaks as needed. Allow bars per system to vary with density. Recheck dense pages, continuing curves and octaves, accents, dynamics and adjacent parts. Preserve pitch, onset, duration, velocity and playback settings. Four systems was the target for this staff quintet. Other ensembles and Jianpu have their own targets.

V21a · Check consistency within and across pages in skyhong staff notation. Use common spacing baselines on ordinary full pages. Allocate spare vertical room between parts and keep clear system separation. Avoid fixing three system starts while leaving crowded parts and large gaps between systems. Record every staff position and distance by page. Increase spacing locally only when high notes, marks or curves require clearance in the actual render. Treat first-page titles and incomplete final pages separately, and choose the target count by ensemble. Keep accepted Jianpu heights separate from a request to reflow the staff edition.

V22 · Inspect Jianpu interpart and intersystem spacing on every page under J13a–J13b. From the current render, record system starts, systems and part rows per page, ownership and visible clearance of marks, bottom alignment of the opening and full pages and continuation positions on the last page. For a quintet with a full second page, compare staff positions in the four opening systems with those in the last four systems of page two. Rebuild and recheck after changes to the paper or title. Zoom in on dense bars and symbols spanning barlines or systems. Check meter, tempo, rehearsal marks, measure numbers and tuplet brackets against surrounding notes and curves. Give each page a pass, revise or uncertain result and identify the system, bar or part. Use geometry for locating issues and the actual glyphs and lines for clearance. Recheck every affected page after reflow.

V23 · Under A08a–A08b, verify double bass clefs, fundamentals and octave-reed playback separately. Save and reopen and check the bass F clef with 8 below at system starts and clef changes. Compare performed fundamentals accounting for clef, ottava and instrument transposition to avoid a second octave drop. Both editions need matching fundamentals and playback layers. Check a synchronized p+12 for every p, including sustained notes, ties across bars and the lowest range. Verify −10 dB upper relative gain as audio, independent of MIDI velocity. If the patch includes octave reeds, inspect layers and gain and avoid duplicating events. Record unknown internal balances as unverified. Report layer gain, sounding pitches and listening separately. Listen for a dominant low layer, audible upper octave and no duplicate attacks. Updating the rule does not update or verify an existing score or sound.

## When resolving a particular issue

V25 · Let the plugin handle Jianpu collisions under J08b, J10a and J23a. Rebuild after note edits. Make manual overlay adjustments only for known plugin limitations. Find all instances in the work, save and reopen normally, and compare musical data. If a new render contradicts a prior result, identify the invalidated scope.

V26 · For same-stem double stops, record source position, both noteheads and tie endpoints per part. Distinguish missing notes, hidden notes and equivalent notation with clefs or ottavas. Show both notes in staff notation and use J16–J20 in Jianpu. Add a note only for a confirmed source omission and record the musical diff. Where both notes already exist, inspect the render. Total note count cannot tell whether every double stop is visible.

V27 · Inspect all plugin-positioned hairpins under J32. Record the part, musical endpoints and all visible segments. At high magnification, check that the line and full opening clearly belong to the part’s digits, lowest underline, lower octave dots or chord symbols, and clear the next part. Include continuing segments. Verify musical endpoints, dynamics and playback before and after. Keep normal positions and whitespace below the content on incomplete final pages.

V27a · The plugin places native Dynamic markings under J32a. Check Expression, StaffText and spanner text such as cresc. and dim. separately. Record part and beat and zoom in to verify clearance from its own digits, dots, underlines and chord symbols and from neighbors. Verify actual positions after save and reopen.

V28 · Convert a staff score directly, save, reopen and rebuild once. Compare both renders under J02a, J03b, J03c, J03d, J15, J32b and J32c. Measure widths, beat centers and margins from the outer glyphs to both barlines in matching bars. Check dense eighths, subdivided last beats and clearance around lowered mf and mp. Zoom in on accidentals and neighbors, triplets, curves and hairpin ends beside dynamics. Confirm a left title, right credits, one rule and no cover photo. Check for cumulative shifts and compare musical events and mixer settings.

V24 · For staff notation check meter, pickups, beams, syncopation, rests and independent voices under N01–N12. For medleys, verify constituent tunes and transitions under W02a. A shared motif alone does not establish tune identity, and a reference title does not establish the identity of every section. Keep source performance, reconstructed rhythm and native score as separate records. Matching pitch and onset counts do not establish correct rhythm, form or readability. See [Readable staff notation](../engraving/readable-staff-notation.md).

V24a · In a medley list the actual key of each section and where each key signature takes effect. Under N09a check both staves, transitional pickups, naturals and note spelling. Under N07a distinguish deleted rest objects, necessary retained structure and disabled editing hints. Verify actual musical data and rendering after reopening the score.

V24b · Check the pianist’s right and left hands, independent voices and displayed staff under N08a–N08c. Trace hand assignment and continuous beams note by note in passages with accompaniment beneath sustained melody, bass octaves with inner voices and rising or falling cross-staff figures. Even after scanning simultaneous spans throughout, check holds and hand motion. Save and reopen to verify cross-staff properties, tie endpoints and sounding events. Zoom in on stems, beams and nearby noteheads. Report data comparisons, hand analysis, visual checks and a pianist’s tryout separately.

Record representative passage locations, profile, application and font versions, intended results, actual renders and whether edits should affect playback. Inspect the chosen reference layout before checking dense passages and the full new work. Publish only authorized regression data or minimal examples, without redistributing third-party editable works. Test the user’s piece itself instead of substituting a new four-bar exercise.
