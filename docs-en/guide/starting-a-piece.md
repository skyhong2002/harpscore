---
title: Ensembles and notation profiles
summary: Choose a starting layout for the ensemble and notation, then establish and verify the music.
---

# Choose an ensemble and notation profile

Read the [workflow](workflow.md) and [layout tryout](tryout.md) before choosing a layout for the instrumentation, notation and profile. Work from the current task’s original score, audio and arrangement decisions.

## Choose by instrumentation

| Ensemble | Parts | Notation |
| --- | --- | --- |
| Solo | One harmonica | Staff or Jianpu |
| Solo with piano | Harmonica and piano grand staff | All staff notation, or Jianpu harmonica with staff notation for piano |
| Duet | Two harmonicas in a combined score | Staff or Jianpu |
| Duet with piano | Two harmonicas and piano grand staff | Choose by deliverable and retain native piano voices |
| Quartet | Two chromatics, bass and chord harmonicas | Staff or Jianpu |
| Quintet | Three chromatics, bass and chord harmonicas | Staff or Jianpu |

Choose [shared layout assets](layout-assets.md) that match the instrumentation. Apply styles, part definitions and Jianpu glyphs separately. [Provenance](../../layouts/summer/provenance.json) traces the layouts. Verify the new music, part assignments and form from their own sources, and test the combination in the new score.

## Establish the music and notation

Save a working copy. Set title, credits, instruments, ranges, meter, tempo and key. Build the music from verified sources. For an existing native score, check version, verification record and hash first. Use musical material from the current work.

Generate Jianpu from staff notation using the [conversion plugin](../engraving/jianpu-plugin.md). If needed, run HarpScore Ensemble to set the instruments, then run HarpScore Jianpu or `python3 tools/harpscore_jianpu.py convert` with the file paths. Rebuild after note edits and inspect the actual display in MuseScore. Keep the piano grand staff and independent voices. Provide the music before running the plugin.

## Verify and finish

Keep the editable score, musical events and verification record. Previous checks apply to their named files and rules. Use the chosen profile and current rules to test representative passages, complete the piece and report evidence under [Verification and delivery](../rules/verification.md).
