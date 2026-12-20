---
title: Jianpu collisions and comparisons
order: 7
summary: Render fixed-C Jianpu in MuseScore, locate overlapping marks, inspect detail views and compare native events and MIDI across a rebuild.
---

# Check fixed-C Jianpu for collisions

## Choose the editions to inspect

Run these commands at the root of the Git checkout or extracted HarpScore skill. Use Python 3.9 or newer and a MuseScore Studio installation that can load plugins. This workflow was tested with 4.7.7. The standalone MuseScore plugin download omits the Python tools. Save the score and keep the original and manual adjustments. Choose a **new local output directory** for each run and process one score at a time.

Inspect a saved HarpScore Jianpu score with its existing layout.

```sh
python3 tools/harpscore_jianpu.py inspect numbered.mscz audit-old
```

To compare editions, start with harmonica parts in staff notation. Convert, reopen the new file, render both editions and compare playback data. Rebuild once more to check for cumulative shifts under V28.

```sh
python3 tools/harpscore_jianpu.py inspect staff.mscz audit-new --rebuild
python3 tools/harpscore_jianpu.py inspect audit-new/numbered.mscz audit-repeat --rebuild
```

Inputs may be MSCZ or MSCX. Specify the executable with `--mscore` if necessary. Use `--plugin-root` for the plugins directory that MuseScore scans in Preferences. It defaults to the same directory lookup as the [conversion tool](jianpu-plugin.md). Each inspection creates its own temporary subdirectory there and removes it on exit, leaving the installed plugin intact.

## When the inspector tries a second layout

Only `inspect --rebuild` uses rendered ink from the reopened score for a second pass. The standalone plugin and `convert` produce the first layout. Inspection without `--rebuild` is read-only. Keep the original and rerun from the same input for a reproducible comparison.

- If the meter touches an octave line marked ⑧ on its staff or a measure number, look for nearby free space. Only lift `rit.` or `pizz.` further if the first pass already raised the default text and it touches the octave line, meter or small x. Skip manual offsets and duplicate labels in the same measure and staff. Even the first pass preserves positioned `rit.`, `pizz.` and `a tempo`. Check warnings about nearby digits, octave lines, tempo and rehearsal marks.
- When every staff uses Jianpu and space remains at the left, shift all parts together to clear the right barline. Skip existing spacing without a matching automatic adjustment record.
- Try once. Recheck moved text against all rendered ink. Every target must clear. Reject increases in overlap area beyond 0.001 square staff spaces and new high-confidence contacts. Reopening must show no new intersections or warnings, no loss of mark coverage and the same system and page breaks as the first layout. Otherwise the complete first layout stays in place for review. Stop delivery on a music or MIDI mismatch or an incomplete conversion or render.

`clearance.json` records the initial count, net reduction, rejection reason and each adjustment by measure, tick and offset in staff spaces. The one-based `targets` refer to the initial `issues` array in `report.json`. If the trial passes, find the first layout and crops in `initial/` and the final score in `numbered.mscz` at the output root. If there is no suitable adjustment or the trial is rejected, use the report at the output root.

## Locate a finding

Open `index.html` in the output directory in a browser. This offline summary groups locations, marks and detail views for manual review. After a rebuild it also shows the native event and MIDI comparison.

Use `summary.json` for machine-readable page count, number of overlapping pairs, warnings, renderer and hashes. The `fontsRequested` list records requested fonts. Check actual substitutions on the rendering machine. Without a rebuild, `musicUnchanged` is `null` because there was no comparison.

- **Page inventory** lives in `report.json` inside the report directory. Check every page under `coverage`, then read `warnings` and `issues`. Each finding is one pair of marks. Four marks in one pile can produce six findings.
- **Location** comes from `page`, `system`, `part`, `staff` and `measure`. Pages, systems, staves and measures count from 1 in score order. Printed measure numbers can differ. Use `marks` and `kind` to identify the symbols and `ticks` for known start times. A continuing curve may start on the preceding system.
- **Detail views** open at the `crop` path relative to the report directory. Red and blue highlight the two intersecting paths. Check their names and the full-page SVG. When `estimated` is true, a location is missing or `confidence` is `review`, confirm the part and beat in the detail view first. A `high` rating indicates stronger evidence of ink overlap. Check the original page to assess readability.

The analyzer locates marks using layout coordinates from the reopened score and checks intersections of filled glyphs and strokes on MuseScore’s exported SVG pages. Overlapping bounding boxes alone, components of a single chord symbol and underlines crossing barlines do not establish a collision. Identical curves with the same style, staff and tick count separately under `coincidentCurves`. Zoom in on pages with `unmatchedCurvePaths`, `unmatchedTextPaths`, `unmatchedDynamicPaths` or `unmatchedTupletPaths` to verify marks that could not be located.

Checks focus on the Jianpu overlay, dynamics, tuplet brackets and curves. The analyzer also checks the overlay against ornaments, trills, fermatas and lyrics. Some native and overlay pairs, such as images and digits, remain outside scope. Tiny contacts, narrow gaps, unusual fonts and unmatched paths may escape detection. Follow V22 in the [verification guide](../rules/verification.md) on every page, even with zero findings.

## Verify a correction

Chord dynamics normally sit beside the chord symbol under J10. If both sides are occupied, the plugin may move the dynamic below the symbol and warn. Check its beat and clearance to the next part. Rebuilds preserve recognized manual dynamic positions. For older Jianpu with no record of automatic placement, keep the original and compare a fresh conversion from staff notation. Magnify tuplet brackets and numbers near octave dots and accents under J23a. Check both ends of cross-system curves under J21. When uncertain, keep the original and record the page, part, measure and marks for review. Rerun the plugin after native note edits.

The plugin remembers automatic tuplet endpoint positions so it can adjust the bracket after note edits. It preserves manually changed endpoints. To return a Chord dynamic to automatic layout, enable automatic placement in Studio, reset both offsets to zero and rebuild.

**Ornaments in older editions** may already be fixed to line zero, which can change the auxiliary pitches of a trill. If the plugin warns about this, compare MIDI against the original staff score and convert from that score again if necessary. “Unchanged” compares against the supplied input. It cannot establish that an older edition plays the same as the original staff score.

With `--rebuild`, the tool also saves `numbered.mscz` and `conversion.json`. Open `pages.html` in the regression directory and follow the same measures if page breaks change. See `regression.json` for the native and MIDI comparison and the adjacent files for both sets of events. The tool compares MIDI byte for byte and decodes track, channel, pitch, onset, duration and velocity. It keeps duplicate unisons, pairs overlapping notes of the same pitch in onset order and records extra releases separately. Any MIDI byte difference blocks layout-only delivery even if the notes match. These tests cannot establish timbre, mix or listening results (V07).

An `inspect` exit code of 0 means the inspection completed. Review findings and warnings. Code 1 indicates a failed regression comparison and 2 an incomplete inspection. Stop delivery on either failure. Native verification may stop conversion before the full comparison. Check `conversion.json` in that case. Diagnose export failures before trying again.

## Rerun from saved evidence

These commands reuse the rebuild above without launching MuseScore. Keep both MIDI exports, all SVG pages and each corresponding `layout.json`. Collision checks verify score and page hashes. Page comparison also requires the MIDI hashes recorded by `--rebuild` to catch mismatched exports even when the two MIDI files agree. Omit both SVG arguments to check music only. In that case, verify that each MIDI file came from the matching edition yourself.

```sh
python3 tools/jianpu_collisions.py --score audit-new/numbered.mscz --svg-dir audit-new/svg --output check-pages
python3 tools/jianpu_regression.py --before staff.mscz --after audit-new/numbered.mscz --before-midi audit-new/before.mid --after-midi audit-new/after.mid --before-svg audit-new/before-svg --after-svg audit-new/svg --output check-music
```

Reports, images, MIDI, event files and comparison pages may contain private score content. Keep them within the authorized audience and out of public packages.
