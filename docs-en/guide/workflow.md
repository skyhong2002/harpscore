---
title: Starting with a new piece
summary: Verify sources and work through the arrangement and engraving of a complete piece.
---

# Starting with a new piece

## Three essentials

Provide the title and a reference recording or score, the instrumentation and playing level. Reuse selected style settings for other choices. State assumptions and ask only about missing information that would change the music.

W01 · Establish requirements. Record reference version, passages or duration, key, tempo, instrument models and ranges, playing level, accompaniment and requested editions. Track format separately from publication destination.

W02 · Verify sources. Inventory sections and parts, including opening percussion, melody, harmony, countermelody, bass and ending. Flag unclear pitches and document simplifications separately. Check the original scan and intermediate transcription independently. Use other instrumentations to locate questions. See [Source and instrumentation checks](../rules/source-verification.md). Acquiring legally available audio is source collection. Transcription by ear requires listening.

W02a · For a medley, map performance time, tune or quotation, source measure and new measure. Distinguish full tune changes, quotations, variations, transitions and recurrences. A change in key, tempo or texture alone cannot identify a tune. Record search results, listener identifications and note comparisons separately. Account for transposition, pickups and cuts in the reference arrangement. Use automated similarity to find candidates, then read the identifying phrase and surrounding transitions before assigning a title or start. Keep uncertain titles unconfirmed. Use individual tune references for rhythm and notation while retaining the specified performance’s harmony, transitions and notes.

References can contain quotations, simplifications, errors and pickups of differing lengths. Check actual staves, melody and bar lengths before relying on titles or website labels such as Piano Solo or Duo. When a solo piano score is unavailable, explicitly identify the melody part used from the full score. See [Readable staff notation](../engraving/readable-staff-notation.md) when reconstructing from performance.

W03 · Arrange. Establish the complete melody and form, then assign roles. Check playability on representative melody, dense rhythms, handoffs and ending passages. Fix any arrangement issues before expanding to the full piece. Sample beyond the easiest opening bars.

W04 · Complete the staff edition and generate Jianpu with the [conversion plugin](../engraving/jianpu-plugin.md). Run `python3 tools/harpscore_jianpu.py convert` with the score paths. Its `verify` step checks playback data. Make note changes in the staff master and convert again. Record breath-related shortening or simplification as musical changes.

W05 · Verify rhythm, roles, ranges, rendering and actual playback under the verification rules. Test a new application or export path on a small case first.

W06 · Track editable scores, PDFs, demos or accompaniment and cloud publication separately. A user may request local staff and Jianpu scores first while PDF, MP3, Drive and spreadsheet work is paused. Continue the scores within that scope. Verify them through the normal MuseScore window, save and reopen, and resume other outputs when instructed.

## Distinguish four kinds of edit

- Transcription correction follows the reference more closely. Record its part and location.
- Adaptation changes difficulty, register, instrumentation, breathing or handoffs. Record why.
- Notation changes cover ties, beaming groups, Jianpu sustains and octaves. Preserve musical events.
- Layout changes cover fonts, spacing, breaks and headers or footers. Preserve the music.

## One folder per piece

Suggested folders are `01_Scores`, `02_PDF`, `03_Audio` and `04_Edit_Exports`. Track versions in metadata and change notes while keeping working filenames stable. Archive old drafts outside the active folder with inventory and hashes.

A full score, a combined performing score and individual parts are separate deliverables. Only create separate duet parts on request.
