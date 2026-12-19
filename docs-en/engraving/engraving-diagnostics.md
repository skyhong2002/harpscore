---
title: Engraving diagnostics
summary: Inspect collisions, wide measures and known limitations in MuseScore. Verify the render again after adjustments.
---

# Diagnose collisions and unusually wide measures

This workflow applies [V06, V14 and V15](../rules/verification.md) to staff and Jianpu scores. Follow [Source and instrumentation checks](../rules/source-verification.md) for musical sources. The [Jianpu conversion plugin](jianpu-plugin.md) measures spacing, alignment, underlines, ⑧, chord symbols and dynamics. Fix the staff score or the plugin and reconvert before manually adjusting coordinates. Inspect the actual score to verify clearance.

After saving, [inspect the rendered Jianpu pages](jianpu-collisions.md) and open the crops by page, part, measure and mark. Use `--rebuild` to save a new numbered score and compare native events and MIDI.

## Freeze the version and inspect the render

Keep a baseline and hash. Record MuseScore version, font, profile, page size and zoom. Preserve manual note edits. After reflow or reopening, use current page numbers and captures. Inspect every page in the normal window and zoom in to verify the ink. Intersecting boxes are candidates, and disjoint boxes can still be hard to read.

Intentional contacts include a stem with its head, a beam with its stem, ties or slurs at their own endpoints and connected barlines. A line crossing unrelated digits, accidentals or parts is a defect. Record each candidate as confirmed, intentional, visibly clear or unresolved, with position and reason.

When zooming in, check at least:

- Dynamics and hairpins sit near their own part and clear the next part and curves above.
- 8va and 8vb, dashes, hooks and continuations belong to the correct part and clear adjacent parts despite ledger lines.
- Trill text, waves and endpoints clear curves, octaves and the part above. Inspect continuing trills segment by segment. Their positions are stored on each Segment rather than retained from the parent offset.
- Tuplet beams, brackets and numerals stay near their group. Check dense passages, groups beginning with rests and system crossings.
- Inspect all tie and slur continuations. Short and long segments may need different control points. For intersecting adjacent curves, change direction or visual offsets and retain native endpoints.
- Measure numbers are obstacles too. Try small horizontal shifts for rit. and accel. while keeping their musical beat.

## Check known plugin limitations

Read warnings and `lineResidual` in `last-run.json` before inspecting the pages. Review the [plugin’s known limitations](jianpu-plugin.md).

- Stray native augmentation dots beside dotted rests in the GUI. Use `convert` or hide the dot (J22).
- Unconverted voices 3 and 4 where their rhythm differs from voice 2.
- Chord dynamics crowded on both sides or symbols colliding at every tuplet division. First adjust system breaks or bar widths in the staff score and reconvert. Apply and document local edits only if needed.
- A measure too wide for a system. Change the breaks in the staff edition and reconvert.
- Tempos and rehearsal marks above the overlay must still clear the title and preceding system; a tempo mark at a rehearsal letter sits to its right, so also check that a long tempo text stays inside the right margin (D134).

## Find anomalously wide measures

Scan pages for sparse beginnings, crowded endings, stretched bars with little music and short last systems. Compare bars with similar meter, instrumentation, font and content. Account for part names, key signatures, long symbols, meter or key changes, rehearsal marks, pickups, breaks and closing measures. Even an all-rest bar needs room. A uniformly stretched system often breaks too early. A single wide bar often has local stretch or text clearance.

On a copy, try including one more bar with `LayoutBreak` set to `nobreak` or `line`. Inspect the busiest part, continuing segments and pagination. Hidden playback does not necessarily free horizontal room. Keep playback voices.

## Make small changes and recheck

1. Try one sparse and one dense system. Check local stretch, forced breaks, offsets and automatic clearance before applying a minimal change.
2. Check the system, neighbors and page foot. Resolve local collisions without reducing the whole score or removing music or marks.
3. Compare pitch, onset, duration, velocity, voice, curves, controls and playback setup before and after. Use Jianpu `verify`. Track authorized music changes separately.
4. Save, close and reopen. Review all pages, log the page count and measure ranges, and zoom to at least 100% for representative, edited and system-crossing passages.
5. Report scope and versions separately for page review, zoomed details, source comparison, data diff and listening.

## Reuse evidence

Describe version differences if reusing visual evidence. A playback-only change may retain the visual evidence when other content is confirmed identical. Verify new playback separately. Changes to notes, text or styling require fresh checks of affected pages. Public records contain methods and permitted minimal examples. Keep private paths, full third-party scores and unauthorized images out. Flag any version lacking matching visual evidence.
