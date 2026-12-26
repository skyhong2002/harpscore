---
title: Jianpu conversion plugin
summary: Convert harmonica staff notation to fixed-C Jianpu in MuseScore 4.7 and rebuild it after note edits.
---

# HarpScore Jianpu conversion plugin

## Installation and use

The website’s MuseScore plugin download contains a `harpscore` folder. Copy it to the plugins folder shown in MuseScore preferences. Restart MuseScore and enable it in Manage Plugins.

After enabling it in Plugins › Manage Plugins:

1. Keep the staff edition as the source and save a separate copy for Jianpu.
2. If the instruments are not harmonicas yet, open **HarpScore Ensemble: Harmonica Parts**. Choose **Chromatic**, **Chord** or **Bass (DB H.)** for each part, or **Keep** to leave it unchanged. Check the name preview before choosing **Apply roles**. The names written to the score, such as C H. 1, Chord and DB H., stay the same in both languages.
3. Run Jianpu. Rerun it after pitch or rhythm edits to rebuild the overlay.
4. Follow the [engraving diagnostics workflow](engraving-diagnostics.md). Inspect actual rendering in the normal window, save and reopen.

## Adjusting the layout

Open **HarpScore Jianpu: Adjust Layout** and enter only the changes you want. Page counts are independent of the selected system. Both Ensemble and Adjust Layout use Traditional Chinese for Qt locales in Taiwan, Hong Kong and Macao (zh_TW, zh_HK and zh_MO), and English otherwise. Both languages use the same clipboard format for layout settings.

- **Systems per page** sets the page counts. Enter `4` for four systems on every page or `4,5` for four systems on page one and five on each subsequent page. Leave it blank to skip the page count request.
- **Selected system** sets the system for both the measure move and the staff gap. Count systems from the start of the score. The line below shows its present measures and the number of systems. If the rows are not fixed yet, it notes that they may reflow. Changing this number alone does not move anything.
  - Under **Move a measure**, **Take first** brings the first measure of the next system into the selected system. **Send last** moves the selected system’s last measure into the next system. The arrow points from source to destination. Once the rows are fixed, each choice names the measure it moves. If a rebuild would move a different one, the plugin stops and asks you to check again. If the move would leave a system empty, the dialog says so and disables Apply. Choose **No move** for a gap alone.
  - Select **Set gap on system** to reveal the gap controls. Choose a number and part name from the **Staff** list. Staves are numbered from the top, and the list has only Jianpu staves with a visible staff above them. **Minimum gap** sets the minimum space above that staff. One sp is the distance between adjacent staff lines.

In compact windows, **Moves and gaps ↓** jumps to **Selected system** and **↑ Systems per page** returns to the page counts. Whenever the form scrolls, a link such as **2 edits** appears on the right. Select it to review the summary without applying changes. Page counts, a move and a gap each count once.

Choose **↑ Add count after comma** to enter the next count or remove a trailing comma. For other invalid entries, choose **↑ Fix systems per page** to return to the field.

If **Minimum gap** reads `9.`, add a digit to make `9.5` or remove the decimal point to keep `9`. The hint turns red when you leave the field. Select the underlined message or **Fix gap** in the compact footer to resume typing after the decimal point. A gap must be positive, so complete `0.` with a value such as `0.5`.

Check **On apply** before making changes. If the summary is below the visible area, choose **Review changes** to reach it. Use **Review more** for longer summaries. Choose **Apply and rebuild** after checking the last line.

For **Completed with … warnings**, check the listed pages or parts. A short final page is normal. Expand **Other warnings** for additional issues.

If you see **Rebuild stopped** and **The score is unchanged**, the plugin compared the notes, marks, breaks, gaps and Jianpu numbers before and after the attempt and found no difference. Choose **Back to settings** to return to the form. Your settings are kept and the reason appears beside the field it concerns. The same request would stop again, so change it to enable **Apply and rebuild**. The plugin never retries on its own. Expand **What was compared** for the scope of the check.

If you see **Rebuild failed**, the plugin found a change or could not complete the comparison, so it does not offer a way back. Close the dialog and compare the score with a copy saved before rebuilding. Expand **What to check** for the systems, gap, page breaks and Jianpu numbers to look at.

Before using Undo, check whether you made any later edits. Use it only if this rebuild changed the score and is still the latest edit. If you cannot verify both conditions, keep the current version to avoid undoing other work. When a rebuild is **Completed** with warnings, the layout has been applied. To go back, use Undo before making other edits.

After a result with an error or warning, the plugin remembers the layout values you used. Review the score, reopen **Adjust Layout** and choose **Load last settings** to fill the form. Nothing is applied for you, and a move must be confirmed again. A rebuild without warnings leaves nothing to load. Only layout values are kept, never score or part names.

To use settings in another score, check **Requested layout** in the result and choose **Copy settings** there. When you see **Settings copied**, close the dialog. Closing without copying leaves the clipboard unchanged. After checking the score, reopen **Adjust Layout** and choose **Paste settings**.

If you have edited the form, wide windows show each **Current settings** value on the left and its **New settings** value on the right. Narrow windows list the current settings first, then **Copied settings**, with **Current → New** for short page counts. Check any entries marked incomplete (such as `4,`) or invalid (such as `0,` or `4,,`) and the list of settings that will be cleared or reset.

If the comparison extends below the window, scroll to the end or choose **Review more** until **Replace in form** appears. Choose **Cancel** or press Esc to keep your edits. **Replace in form** fills the entire form with the values shown, clearing any omitted options. An invalid or incompatible paste leaves the form intact.

Pasting never applies changes to the score. Check the system and staff numbers against the current score. If the settings include a move, the confirmation box receives focus. When Apply is disabled, choose **Confirm move first** in the footer to return to the box without selecting it. Select **No move** if the measure has already moved. Select **This move is still needed** only after checking the move direction and the score. Each replacement requires a fresh confirmation for a copied move. Review the summary before applying.

## Plugin commands

| Plugin | Purpose |
| --- | --- |
| HarpScore Ensemble: Harmonica Parts | Assign Chromatic, Chord, Bass or Keep to each part. See [Ensemble settings](#ensemble-settings) for instrument names and Chord notation. |
| HarpScore: Sound Library | Create a saved score copy with the HarpScore Sound Library on Windows x64 or macOS. |
| HarpScore: Staff + Pitch Numbers | Keep staff notation and add handwritten pitch cues above pitched harmonica parts (J16b). |
| HarpScore Jianpu: Convert / Rebuild | Creates the overlay for harmonica staves. Rerunning removes the old overlay first. Piano and other parts stay in staff notation (J19). |
| HarpScore Jianpu: Print Layout | Apply print typography and footers. Distribute measure widths using glyph density and rhythm groups. |
| HarpScore Jianpu: Adjust Layout | Set systems per page, move a measure across a system break or change one staff gap, then rebuild Jianpu. |
| HarpScore Jianpu: Balance Measure Widths | Applies the same measure-width allocation to existing Jianpu while keeping notation and system breaks. Supports all-Jianpu and mixed scores. |
| HarpScore Jianpu: Clear Slurs and Ties | Applies standard curve clearance to existing Jianpu. Checks ties, slurs and system continuations segment by segment. |
| HarpScore Jianpu: Refine Vertical Spacing | Applies curve clearance and adds clearance around parts with vertically stacked pitches. |
| HarpScore Jianpu: Tighten Chord Accidentals | Tightens ♯ and ♭ spacing against their root or slash-bass letters in existing Jianpu. |
| HarpScore Jianpu: Separate Octave Dots | Uses rendered glyphs to separate digits, underlines and octave dots. Centers stacked digits, dots, staccato and accents on a common line and adds needed vertical clearance. |

## HarpScore Sound Library

Save a local .mscz file and run **HarpScore: Sound Library**. If the first recent file uniquely matches the score name, the plugin applies the sounds and opens the copy automatically. Otherwise use 選擇樂譜 to select the saved score, verify the path and click 套用並開啟副本 (apply and open copy). A sibling copy gets the suffix “ - HarpScore” and a number if needed. Only recognized harmonica inputs change. Existing levels, pan, effects, mute states and layout stay intact. Unsaved edits are excluded.

On Windows x64, quit MuseScore and double-click the [HarpScore installer](https://github.com/skyhong2002/harpscore/releases/download/sounds-windows-v2/HarpScore-Windows-x64.exe). It includes Python and uses default folders. macOS requires /usr/bin/python3. On Apple silicon the [HarpScore Sound Library](https://github.com/skyhong2002/harpscore/releases/tag/sounds-macos-v2) installs the plugins and all three sounds under MIT. This excludes original recordings and compositions. The installer unpacks the sounds losslessly. Restart MuseScore and check the Mixer. Label concertina parts Chord or 和弦 for chord harmonica playback.

## Pitch numbers above the staff

Run **HarpScore: Staff + Pitch Numbers** on a copy of the staff score. MuseJazz Text digits indicate pitch while the staff carries rhythm. Read each cue independently. Use sharps only and repeat them on every attack. For example, two B♭ attacks followed by A in one bar read “♯6 ♯6 6”. For octave pairs, label only the upper pitch with its octave dots (J16b). Run again after editing notes, breaks or staff size to replace just these labels. For full Jianpu, start with a fresh copy of the original staff score.

To enlarge digits in a reflowed part, add the custom field `harpscorePitchRowSize` in MuseScore’s Score properties. Enter a value from 9 to 16, such as `11.5`. Leave room between the music and the directions before running the plugin. It aligns digits across each system and keeps existing system and page breaks. A `No clear pitch row at bar` warning means that system used the default local positioning. Move the directions or increase spacing there and run again. Remove the field to restore the default mode.

The plugin places `one`, `two`, common instrument names such as `Harp` and `Flute`, and cues beginning with `Lead ·`, `Reply ·` or `Solo ·` to the left of the corresponding attack. It measures the text, sharps, octave dots and surrounding notation. If space is tight, it keeps the original position. Aligned section headings, tempo and expression text can move down together into the vacated space. When a system opens with rests, the first attack can also bring down a heading from an earlier bar in that system. In single-staff parts with `harpscorePitchRowSize`, existing flexible spacers can also shrink according to clearance above the system. Run the plugin again after changing notes, type size or line breaks.

```sh
python3 tools/harpscore_jianpu.py convert staff.mscz annotated.mscz --pitch-labels
```

The menu uses MuseScore bounding boxes. For dense scores, make Poppler’s `pdftoppm` available on PATH. The command above renders the unlabelled pages in temporary storage, fits the numbers around printed ink and discards the images. Check for `renderedInk` set to true in the report. Without `pdftoppm` it uses the menu’s bounding boxes. Check dense beams, dynamics and ties across breaks at high zoom, especially positions listed in the warnings. Grace notes retain only their native notation.

## Ensemble settings

HarpScore Ensemble applies verified instruments (`harmonica-c16c`, `concertina` reed timbre and `bass-harmonica`) and names (C H. 1, C H. 2, Chord and DB H., D124 and D128). It clears short names so later systems omit labels.

- For Chord, it sets a single rhythmic line with a two-bar percussion clef, no key signature and up-stems. It uses the Large diamond group for short slashes and upright open half and whole notes. It matches hidden reed sizes to the visible head (A07a, A07b).
- The plugin does not lock breaks. Check existing layouts under V18a.
- It places chord symbols under the rhythm and dynamics below the symbols (J10). It preserves pitch, duration and velocity.

## Source installation and batch use

`plugins/HarpScore/` provides ensemble setup, Jianpu conversion, and layout tools for existing Jianpu. `jianpu-core.js` implements the conversion rules shared with the tests.

From a checkout, copy the entire `plugins/HarpScore` folder into your MuseScore user plugins folder, renaming it `harpscore`. See Preferences › Folders › Plugins, typically `Documents/MuseScore4/Plugins/harpscore`. MuseScore 4.7 plugin discovery does not follow symbolic links. macOS protects Documents, and a permission dialog can block unattended batches. Configure MuseScore to use a folder outside Documents if needed. Alternatively, install to the folder in MuseScore settings or `HARPSCORE_PLUGIN_ROOT` with:

```sh
python3 tools/harpscore_jianpu.py install
```

For batches or agents, run the same plugin in MuseScore without a window:

```sh
python3 tools/harpscore_jianpu.py convert staff.mscz numbered.mscz
python3 tools/harpscore_jianpu.py verify staff.mscz numbered.mscz
```

After saving, [inspect the rendered Jianpu pages](jianpu-collisions.md) and open the crops by page, part, measure and mark. Use `--rebuild` to save a new numbered score and compare native events and MIDI. Only `inspect --rebuild` in the full toolkit tries and verifies a second layout for meters, selected staff text and barlines.

`convert` installs the plugin and runs `mscore IN -o OUT --extension musescore://extensions/v1/harpscore/harpscorejianpu.qml`. It hides native rest dots unavailable to the plugin API, emits a report and runs `verify`. It stages the result in a temporary file and asks MuseScore to open it with `--score-meta`. The command replaces the destination only if the plugin succeeds, MuseScore can open the file and verification passes. On failure the temporary file remains for inspection and the previous edition remains in place. The open check catches structural damage such as a line anchored at a rounded tuplet position, even if playback data matches.

`verify` compares parts using actual timing, including offsets and tuplet ratios. It checks pitch, spelling, duration, muting, techniques, grace notes, tie endpoints, dynamics, tempo, ottavas, hairpins, keys, meters and repeats. Overlay text, underlines, anchor rests, visibility, color and position are display properties outside this comparison. MuseScore reads dynamic velocity 0 as the default for its mark, and `verify` uses the same interpretation. The plugin changes display while preserving playback data.

## Automatic layout during conversion

Both **Convert / Rebuild** and `convert` run the layout in one pass through the plugin. The separate repair commands are optional.

- On first conversion of a standard title frame, position the title at left and credits at right, hide a large cover photo and reuse or add a thin rule above the subtitle (J15). Leave unrecognized frames intact and preserve manual title edits on rebuild.
- Measure accidentals against their own digits, balance measure widths by density, then align matching quarter-beat bars (J02a, J03b). Adjust consecutive eighths and beats before a subdivided last beat. Check adjacent glyphs before balancing barline margins (J03c, J03d). Mixed scores retain native staff spacing constraints and skip beat and margin adjustments.
- When first converting a quintet entirely to Jianpu, redistribute crowded eighth-note systems under J12a before spacing individual bars. The report gives the number of moved breaks in `lineBreaksMoved`. On reopening, check continuing curves and dynamics at new system starts and compare quarter spacing across adjacent systems.
- Keep tempo and rehearsal marks clear of system numbers. Trim visual hairpin ends beside native dynamics (J32b). Review warnings for lines too short to trim.

On rebuild, the plugin removes its previous horizontal hairpin trims before measuring the new endpoints. The report records `titleRule` when the frame was handled, `accidentalsChecked`, `accidentalsSeparated`, eligible `quarterBars`, `regularRuns`, `barlinesBalanced`, `quarterBarsLimitedByBreaks` and `hairpinsTrimmed` where applicable. Existing breaks and minimum clearance can limit equalization. Inspect the reopened score under V28. For an MSCZ source and destination, `convert` also restores missing `audiosettings.json` when part IDs match and reports `audioSettingsRestored`.

## Print layout and local adjustments

Save a copy of the staff score. Choose **Print Layout** for a print edition or **Convert / Rebuild** for the original layout. After note edits, **Convert / Rebuild** retains the print edition’s settings.

- The preset styles the existing title frame with a bold title, italic subtitle and smaller credits. The opening tempo sits separately at the left and keeps the original note unit. Later pages center the running title. The footer centers the copyright metadata and places the page count at the right. Add a missing title frame or copyright in MuseScore as needed.
- The plugin uses actual system breaks, then allocates widths by glyphs and rhythm groups at shared onsets (J03a). A new all-Jianpu quartet uses 7.2 staff spaces between parts with a target of four systems on page one and five thereafter. Other ensembles initially follow the available height. A short last page retains whitespace.
- Open **Adjust Layout**. Leave the page counts empty to keep page breaks. Enter `4,5` for four systems on the first page and five thereafter, or specify a count for each page. The last value repeats. Count systems from 1 across the entire score. Take the first measure of the next system or send the last measure forward. To set a local gap, check the box and enter the lower Jianpu staff number and the minimum gap above it in staff spaces (sp). Count staves from 1 at the top.
- **Apply and rebuild** saves native system breaks, page breaks and spacers. They persist on rebuild. Collision clearance can increase a gap. Check `warnings` and `pageStarts` (first measure of each system, grouped by page) when the available space limits the count. Inspect curves, underlines, octave marks and page turns after moving a measure.

These commands create a print edition, bring a measure into system 2 and adjust the gap above staff 3 there, then rebuild. Use `--move 2:-1` to reverse the move. Both `--move` and `--gap` are repeatable.

```sh
python3 tools/harpscore_jianpu.py convert staff.mscz print.mscz --print-layout --systems 4,5
python3 tools/harpscore_jianpu.py convert print.mscz adjusted.mscz --move 2:+1 --gap 2:3:10
python3 tools/harpscore_jianpu.py convert adjusted.mscz rebuilt.mscz
```

## Role detection

Names take precedence over instrument IDs. Chord in the name selects Chord. `bass-harmonica*`, DB H., D. Bass, Double Bass and BASS select Bass. Other harmonica parts select Chromatic, including harmonica or melodica sounds and names such as C H. 1, Chromatic H. I, Chromonica II, CHR. 3, 1st., Part I and TREMOLO. Piano, glass harmonica and other parts remain in staff notation. Hidden parts such as Chord Playback are skipped.

The score metaTags `jianpuChromaticUnpointedC` and `jianpuBassUnpointedC` set the octave for an undotted 1, such as C5, C3 or C4. With no setting, use C5 and C3 and write them to the result (J01).

## Conversion behavior

- Fixed-C digits use sounding pitches, computed from `Note.pitch` plus the ottava offset from `Staff.pitchOffset` (J01 and J01a). Ottavas retain playback and are hidden (J20).
- Reset accidentals by bar and octave and omit repeated accidentals on rewritten tied digits (J02, J07a). Shrink and stack non-octave double stops (J16). Three or more pitches on one harmonica use 0.6× type and tighter spacing, centered on the single-note line with clearance from the part above. Place the upper digit’s low dots and the lower digit’s high dots within the stack. Open the gap for multiple dots. Put the lowest digit’s lower dots below the lowest underline (J08b).
- Convert all voices on each Jianpu staff (J16a). Combine matching rhythms as stacks or ⑧. Use separate rows and underlines for different rhythms. Replace staff-only meter glyphs, such as 5/4+4/4, with equivalent text.
- Show octave double stops with the lower digit and a dashed ⑧ span with an end hook. Continue across bars and rests until a single note. Hide the upper note’s ties (J20). Measure and keep the span and ⑧ above accents, small x staccatos and upper dots. Check each continuing segment against the digits on its system.
- Break underlines by beat (half notes in 2/2, dotted quarters in 6/8 and quarters otherwise) under J04 and J18. Use one sustain dash per beat and put augmentation dots where the original value ends, accounting for tuplet timing (J06, J07 and J23). For continuations use digits, dashes or dots per J07a.
- Set grace notes as small digits above and left of the principal note, with their own accidentals and dots (J01a).
- In a bar containing a fermata, retain the original sounding positions throughout. Place marks without existing anchors by beat interpolation to avoid a hidden rest ending a hold early. Preserve already fixed native note positions on rebuild to keep MuseScore trill playback.
- After layout, align underline ends with the first and last digit glyph edges in the group. This keeps dense groups inside their barlines (J05).
- Place hairpins below the owning part’s lowest content in the span. Put trills above digits, stacks, marks, curves and ⑧. Raise ties above the highest stacked digit (J21 and J32).
- After layout, measure tie and slur endpoints and full spans individually. Raise curves that crowd digits, accidentals, dots or accents. Move colliding ⑧ lines or time signatures as needed. Add interpart space if a curve encroaches on the previous Jianpu part (J21).
- Add room around stacked pitches based on actual clearance from neighboring part marks. Repeated passes reuse existing adequate clearance (J13c).
- Use MuseScore’s narrow-sidebearing FreeSans ♯ and ♭ for chord symbols. Keep letters, numbers and chord qualities in Avenir Next (J10b).
- Center octave dots on visible glyphs and clear digits and underlines. Increase room only around dots within stacks before placing nearby dynamics, accents and curves (J08b).
- Write small x staccato above the digit in Avenir Next 8 pt. Keep hidden native dots for playback. Show only the accent where both are present (J08c). Align the marks with the digit’s visible center and stack them above digits, dots and accidentals with the small x closest to the digit (J08a).
- Widen dense figures such as thirty-seconds, sixty-fourths and septuplets. Measure visible glyphs at shared positions across the system and allocate space from sparser bars to denser ones, checking line breaks (J03a). Include native noteheads, accidentals, rests and chord symbols in mixed editions. After rebuilding the overlay, measure spaces between adjacent rhythmic positions and increase leading space before a crowded position (J03). If the system is still too wide, adjust breaks under J12.
- Write chord x/X per J09a, with one tie arc per attack however many reeds sound (D135). Center symbols below the attack in Avenir Next 9 pt. The baseline is 3.1 staff spaces for quartets and larger and 4.4 for smaller groups. Measure after layout and move down only a symbol that needs room, leaving 0.4 staff spaces below the lowest stacked underline. Hide native symbols while retaining their data (J10). Place triplet brackets above the digits (J23).
- Clear short names to show part labels only on the first system (J14). The CLI also hides brackets spanning only Jianpu staves, which the plugin API cannot do. Keep the piano brace. Measure and place tempos and rehearsal marks above a bar’s overlay; a long tempo text is checked against every bar it spans. Heights are kept relative to the system’s digits: once the marks are fixed, MuseScore releases the room it kept for them and a system can move up, so the marks are corrected against the digits afterwards. Move a rehearsal letter to the right of the measure number when it starts a system; a tempo mark at the same spot goes to the right of the letter, on the same line. If a mark on the first system reaches into the title frame, widen the frame’s bottom gap (D134). Meter labels, tempos and rehearsal marks also clear the staccato x, articulations and tuplet brackets raised over the digits; a plain staff text such as rit. or dolce moves up off raised accidentals and octave dots, then clears tempo and rehearsal marks. After curves and text settle, recheck the staff text against the tempo and rehearsal frame separately. Lift the staff text clear even if it overlaps only the tempo (J14, D135). If Chord is lowest, allow another 3 staff spaces between systems for symbols. Replace any visible single-line chord staff with the invisible Jianpu staff type.
- Use invisible single-line staves without stems or clefs. Join barlines across parts, each the length of the system opening line (D133). Remove extra interpart spacing from staff notation. Use the `layouts/summer` base distances of 7.6 for solos and duets and 6.1 for quartets and larger. Turn off vertical spread, which can stretch parts to fill the page when there are few systems. On first conversion of an all-Jianpu quintet, share some of the space between systems among the parts under J13a. The report gives the number of widened gaps in `quintetGapsPadded`. Rebuilding does not repeat the adjustment. Set the running title (J14 and J15).
- After layout, put dynamics 0.3 staff spaces (0.87 for mf and mp under J32c) below the part’s lowest ink at that position, including digits, lower dots and underlines. Set chord dynamics level with the symbols. Prefer the left unless it would cross the barline or hit text (D130). When clearance is still needed, add only the space required above the next part (J10, J32 and J32a).
- On first conversion, turn source page breaks into system breaks, then paginate according to density and rendered height. All-Jianpu quintets reserve the first position for the title and align four systems with the last four on page two (J13). The report gives the system count `openingSystems` and the actual and target opening positions `openingTop` and `openingTarget` in staff spaces. With five systems on page two, `openingResidual` gives the largest remaining difference between corresponding system starts in staff spaces. Rebuilding after a paper or title change recalculates automatic spacing while preserving a manually edited gap below the title frame. A rebuild retains the Jianpu edition’s page breaks, staff and system spacing baselines and top and bottom margins, with local clearance adjusted for the new glyphs (J13a and V22).

## Verification

The plugin marks each overlay element `#000001`, which prints black, and removes only marked elements on rebuild. When a mark has no attack to anchor to in its part, first reuse another part’s position at that beat. If unavailable, add a marked hidden rest to an unused voice. Skip that rest if all voices have user content, the measure has irregular length such as a pickup, or the duration cannot accommodate the anchor. Attach to the preceding position in the same measure and offset it horizontally in proportion to time after layout. These events are reported as `floated`.

The plugin compares the actual length of every measure before and after. If any changes, it rolls back the batch and reports an error. Underlines and ⑧ lines are corrected against actual digits at the same positions after layout. MuseScore may recalculate or reverse API offsets during layout. `lineResidual` reports the greatest residual in staff spaces.

The plugin writes `last-run.json` in its folder, including counts of created and removed elements and ⑧ lines per part, warnings, errors, octave settings and measure lengths. The CLI includes the `verify` result. Discrepancies between original file lengths and the same file as read by MuseScore appear under `notes` as input inconsistencies.

### Comparison with existing works (2026-11-30)

Compared 20 works with manually engraved Jianpu editions, totaling 16,291 part-measures. Plugin conversion from staff notation took 1–10 seconds per work. Playback data matched for all 20. Part-measures with overlay differences fell from 10,205 to 5,029, including two staff editions corrected under D125. Remaining differences mainly reflected variations among the handmade editions: text triplets, inconsistent underline grouping and sustain notation, and per-note X choices. The comparison checked rhythmic positions of digits, 0, x/X, dashes, augmentation dots, octave dots, accidentals and underlines per staff and bar.

### Page-by-page verification

On 2026-12-02, MuseScore Studio 4.7.7 reopened 194 pages across 23 works refined with HarpScore Jianpu 0.2.25. The check measured rendered digits, small x staccatos, octave dots and underline boundaries on every page and visually sampled representative locations at high magnification.

- 29 pages contained 1,659 small x marks. All 194 pages contained octave dots, totaling 36,535. Both matched digits at the same onset with a maximum horizontal center offset below 0.004 staff spaces.
- Within the measurements, small x marks cleared digits and octave dots, and octave dots cleared digits and underlines.
- MuseScore MIDI exports were byte-identical before and after this repair for all 23 works.

The [page measurement record (CSV)](../../docs/engraving/jianpu-page-audit.csv) lists the per-page symbol counts, horizontal offsets and collision checks by work ID.

These results apply to the named versions and scores. Check actual renders in new pieces under V04a and V22. Inspect dense chords, tuplets and system continuations separately.

## Known limitations

- The MuseScore 4.7 plugin API cannot access a native rest’s augmentation dot. In the normal window, stray dots can appear next to dotted rests. Use `convert` or hide those dots manually (J22).
- If voice 3 or 4 differs rhythmically from voice 2, the plugin converts only voices 1 and 2 and warns. Triplets use native brackets and numerals.
- When both sides of a symbol are occupied, chord dynamics move below the original onset. Check warnings, adjacent parts and manual positions under J10. Symbols may also collide when harmony changes on every tuplet division. The GUI plugin cannot hide Jianpu-only brackets. Use `convert` or hide them manually.
- Ensemble does not add the double bass 8-below clef or the upper octave timbre layer. Set them separately under A08a and A08b.
- MuseScore 4.7 logs `Segment::add() unknown TextLine` when creating a TextLine. The lines still save and reopen. MuseScore 5 changes offset computation. Rebuild after upgrading.
- Tested in local MuseScore Studio 4.7.7 on the 20 works above, the repository duet and quartet examples and synthetic cases for 6/8, 2/4 triplets, 8va, dotted sixteenths, stacked chords and the low bass register. Verify representative passages of new works under [Layout tryout](../guide/tryout.md).
