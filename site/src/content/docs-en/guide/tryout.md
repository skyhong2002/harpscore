---
title: Layout tryout
summary: Check the selected reference layout and render representative passages from the piece at hand.
---

# Verify the selected layout

On first use or after changing the font or renderer, open the actual reference, then check the new piece requested by the user. Keep the reference version and render evidence. Use the requested material for the trial.

## Inspect the actual reference

- Open the user-specified or verified reference in the normal MuseScore window. Check the filename and contents, then inspect page one, ordinary pages, dense passages and the end. Use the current edition.
- Match ensemble and notation. [Layout provenance](../../layouts/summer/provenance.json) stores reference hashes. [Shared assets](layout-assets.md) provide extracted styles, staff definitions and glyph examples. When the user's actual file is available, save a copy and inspect its current state.
- If only extracted assets are available, report that scope. The public package does not grant rights to distribute third-party notes or audio.

## Try the actual music

- Copy the matching layout and replace title, credits and music. Take instrumentation, meter, pickups, repeats, pitch, duration and velocity from the new work’s source.
- Choose the densest and most error-prone passages, including underlines, accidentals, octave dots, ties, rests, chords and dynamics. Keep complete phrases. Do not substitute or invent a four-bar exercise.
- Generate Jianpu with the [conversion plugin](../engraving/jianpu-plugin.md). Inspect actual rendering in MuseScore, zooming in on known limitations, openings and endings. A normal-window screenshot suffices when PDF was not requested.
- For double stops, verify both sounding pitches in the staff edition. Use source-supported notes and verify performance symbols before treating them as transposition or added pitches.

## Complete after the check

Keep musical events before and after, the reference hash, the output and check records. Layout edits preserve performed pitch, onset, duration and velocity. Musical changes need support in the current request.

After completing the work, inspect every page in MuseScore and use plugin `verify` to compare playback with staff notation. Check PDF only when requested. Report opening, export, rendering, player operation and listening separately. After a correction, recheck affected passages and final outputs.
