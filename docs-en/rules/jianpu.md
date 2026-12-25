---
title: Jianpu rules
summary: The layout and notation specification for the harmonica Jianpu plugin.
---

# Jianpu display rules

This chapter defines the project’s Jianpu style and specifies the [Jianpu conversion plugin](../engraving/jianpu-plugin.md). Convert harmonica staves from native notes with the plugin. After pitch or rhythm edits, rerun it to rebuild the overlay. `tools/harpscore_jianpu.py verify` checks that playback data stayed unchanged. Check the actual render for rules marked Plugin. Use judgment for Manual rules and for the known limitations in the plugin guide.

Different regions or ensembles can define their own profiles. Record fixed-do or movable-do explicitly and keep the choice consistent within an edition.

## Pitch, accidentals and octaves

J01 · The fixed-C profile uses 1=C. D major retains ♯1 and ♯4. The unmarked 1 refers to the sounding octave configured for the instrument and stored in the score metaTag. Chromatic defaults to C5 and double bass to C3. C4 can also be selected. Omit the reference label from the page. This changes octave dots only. (Plugin)

J01a · Calculate octave dots from sounding pitch, accounting for hidden ottavas and transposing instruments. Base abbreviated octave double stops on the lower pitch. Grace notes have their own octave dots. (Plugin)

J02 · In full Jianpu, place a small superscript accidental at the upper left of the digit. Within a measure and octave, repeat it only when the accidental state of that scale degree changes. Reset at the barline and track octaves independently. (Plugin)

J02a · Keep ♯, ♭ and ♮ close to their digit with a thin visible gap. Account for glyph shape and size. Leave room for the preceding beat, barline, octave dots, underlines, tuplet brackets and curves. J10 governs accidentals within chord symbols. (Plugin)

## Rhythm and lines

J03 · Space sixteenths closely, eighths a little wider and quarters wider still. Keep minimum glyph clearance and align simultaneous events vertically across parts. (Plugin measures after layout and widens crowded areas)

J03a · Redistribute measure widths within a system according to the space required by visible digits, accidentals, dots and chord symbols. Count a shared rhythmic position once. In the print preset, add clearance at rhythm group starts, counting coincident starts once. For mixed scores, also estimate native staff glyph widths. Leave enough spacing and barline clearance in measures with many rests or held notes so denser measures receive more width. Recheck glyph clearance. If the system is still too wide, regroup under J12. (Plugin allocates width within a system)

J03b · In an all-Jianpu system, give complete measures of the same meter equal widths and even beat spacing when every quarter beat has a column and there are no subdivisions. Include sustain dashes and rests. Measure shared positions across parts to compensate for spacing from hidden durations. Use J03a for subdivisions, tuplets, grace notes and mixed notation. Preserve glyph clearance and system breaks. (Plugin)

J03c · In all-Jianpu scores, match regular quarter beats before a subdivided last beat or tuplet to complete bars of the same meter in the system. Spread dense eighth notes into spare opening space and leave a little more room between underline groups. (Plugin)

J03d · In all-Jianpu scores, balance the gaps inside both barlines using the outer visible glyphs across parts. Shift the contents together to preserve alignment and beat spacing. Respect glyph clearance, manual end barline spacing and system breaks. (Plugin) If ink still crosses the right barline, try again only with room on the left and verify all pages after reopening.

J04 · Break rhythm underlines between beats. In 2/2 use half-note beats, in 6/8 use dotted-quarter beats, and otherwise use quarter-note beats. (Plugin)

J05 · Leave a visible gap between the ends of adjacent rhythm underlines. (Plugin)

J06 · Center the sustain dash “–” on the digit’s height. Do not draw a tie from a digit to the dash. (Plugin)

J07 · Place an augmentation dot at the onset of the extra duration. For example, the dot of a dotted quarter occupies the second beat position. Keep played duration unchanged. (Plugin)

J07a · For a continuation at the start of a bar or at the midpoint of a 4/4 or 2/2 bar, repeat the digit and draw the tie without repeating the accidental. At a beat boundary, use “–” for a continuation of at least one beat. When the previous segment lasts at least one beat and the continuation is shorter than a beat, use a dot “·”. Otherwise repeat the digit and draw the tie. (Plugin)

J08 · Stack the digit, rhythm underlines and lower octave dots in that order with narrow visible gaps. Leave at least about 0.17 staff spaces between the digit and the nearest underline. Shift multiple underlines together, retain the gaps between them and add only the required clearance. Dynamics occupy a separate lane. (Plugin)

J08a · **Alignment** · Center staccato and accents horizontally on the digit’s visible glyph or on x/X for chord harmonica. For stacked pitches, use the lowest digit’s centerline for all digits, staccato, accents and octave dots. **Clearance** · Leave about `0.3` staff spaces between the mark and the topmost ink of the digit or highest stacked digit, upper dots or accidental. **Layout repair** · Both conversion and layout repair measure actual horizontal centers and vertical clearance. Keep the height of marks that already clear the notes. (Plugin)

J08b · Center upper and lower octave dots horizontally on the rendered glyph. Leave about 0.24 staff spaces from digit to dot, and put multiple dots in a vertical column with gaps. Place lower dots below the lowest rhythm underline. When octave dots fall between stacked digits, increase clearance only within that stack and preserve the order of digits and dots. (Plugin)

J08c · Write staccato as a small x directly above the digit. Hide native round staccato dots and retain their playback effect. Show only the > accent when both marks occur on the same note. Omit the small x for chord harmonica. Staff notation keeps the usual dots (D131 and D132). (Plugin)

## Chord harmonica and text

J09 · Use x, X and 0 on the same baseline. X represents an existing accent or strong attack. Keep playback velocity unchanged. (Plugin)

J09a · If the part has written accents, use X only for accented attacks. If it has no written accents, use X for velocities at the profile threshold or higher and above the part’s weakest attack. Use x when velocity data is absent (D126). (Plugin)

J10 · Place chord symbols at bar starts and at actual changes, below the chord rhythm in Jianpu and staff notation (D122). In Jianpu center the symbol directly below x/X and close to the underline with clear separation. Put chord dynamics on the same level next to the symbol. Prefer the left side, switching right if needed to clear a barline or text (D130). Keep dynamics in beat order. If neither side fits, place the dynamic below its original onset and flag the staff gap for review. For staff notation, use a single rhythmic line, slash noteheads, up-stems and no printed key signature. Place dynamics below the symbols (D123, configured by Ensemble). (Plugin)

J10a · Clear the lowest underline with the entire chord symbol. For sixteenths and shorter values, lower the symbol according to the actual underline stack. Preserve harmony and key signatures. (Plugin)

J10b · In Jianpu chord symbols, keep ♯ or ♭ tight against its letter, as in B♭m, F♯°7 and D/F♯. Preserve root and bass spellings. Use narrow-sidebearing accidental glyphs and center the complete symbol. (Plugin)

J11 · Use an even-stroked sans-serif for digits. This project uses Avenir Next. Recheck the baseline, dots and underlines after changing font. (Manual)

## A4 page layout

J12 · Start from roughly four bars per system and adjust according to density. If a page has a single-bar system and preceding systems are crowded, redistribute measures across adjacent systems first. Inspect the densest runs, meter and continuing curves at high magnification. If the last page has only one or two bars, try regrouping with the preceding system or page, then verify phrasing, page turns and symbol clearance. End a short final system at ordinary spacing. If the final system has at least four bars and its natural width is at least 35% of the available width, justify it like an ordinary system. Measure natural width after layout. After justifying, zoom in on dense material before the final barline. (The plugin handles final width and J12a, and can move one measure across a specified system break.)

J12a · On the first conversion of an all-Jianpu quintet with explicit line or no-break marks throughout, check systems dominated by consecutive eighth notes. Remove one bar from each crowded system and redistribute the bars among the lightest of the next three systems, at most one extra bar per system. Aim for similar quarter spacing across neighboring systems. Keep the original grouping when space is insufficient, across meter or section boundaries and on rebuild. (Plugin)

J13 · An ordinary Jianpu page has at most 25 part rows: five quintet systems, six quartet systems or eight trio systems. Use fewer systems where the actual render shows that dense marks, curves or dynamics need more room. All-Jianpu quintets use a default staff space of 1.2 mm. The plugin measures system boundaries for pagination. For all-Jianpu quintets, reserve the first system position for the title. Align the four opening systems with the rendered positions of systems two through five on page two. Use the larger of each pair of corresponding staff gaps when pagination permits. Preserve required clearance and page breaks. Without a full second page, reserve about a fifth of the usable height, accounting for paper size, margins and title height. Distribute gaps across ordinary pages. On an incomplete final page, reuse the corresponding ordinary system positions and leave the remaining space below. The plugin caps intersystem gaps for all-Jianpu quintets following V21a’s consistency principle. Check the actual render for unusual paper or staff sizes and collision-driven exceptions.

J13a · Set spacing between parts before distributing remaining space between systems. Use a common interpart baseline on ordinary systems in the same piece. Make the ownership of digits, accidentals, octave dots, dynamics, curves and chord symbols clear. If the parts are crowded and system gaps are excessive, give space to the parts while keeping system breaks visually distinct. When chord harmonica is above bass, give its symbols and dynamics extra clearance from the bass marks. In a mixed piano edition, account for actual notes, beams and curves in the staff notation. Add space locally in exceptional passages and change the number of systems under J13 if needed. On the first conversion of an all-Jianpu quintet, add 0.4 staff spaces between adjacent parts after resolving collisions. If a system spills onto the next page, restore the affected page’s previous spacing. Preserve confirmed staff and system spacing when rebuilding the overlay.

J13b · Measure intersystem gaps between the upper system’s lowest chord symbols, dynamics, sustains and octave dots and the lower system’s highest measure numbers, meter, tempos and curves. Check the opening system against the title area. For a work of at most two pages with no ordinary full page, use a reference with the same instrumentation and page settings, and leave unused room below the final systems.

J13c · When a part contains stacked pitches, target about one staff space of clearance between the adjacent Jianpu parts’ glyphs at overlapping horizontal positions in that system. Measure digits, octave dots, underlines, curves, dynamics and other visible marks. Add interpart space only when needed. If the extra room pushes a system off its original page, use the original part spacing for that page plus necessary collision clearance. For an octave double stop represented by one digit and ⑧, check the actual visible marks. (Plugin)

J14 · Join barlines into continuous strokes across the parts. Each matches the system opening line in length. Do not extend them below the chord harmonica part (D133). Show instrument labels only on the opening system in both editions (D128). Put meter above the opening barline and measure numbers only at system starts. Omit left-side brackets in Jianpu. Clear the overlay and measure numbers with tempos and rehearsal marks. Place overlapping staff text on a separate line and recheck its clearance from both the tempo text and the rehearsal frame after layout. (Plugin handles barlines, names, meter, brackets, tempos and rehearsal marks. Measure-number settings are manual.) Rendered clearance may nudge a meter away from octave lines and measure numbers. Avoid adding repeated lifts to positioned `rit.`, `pizz.` and `a tempo` on rebuild.

J15 · Omit cover photos in Jianpu. Align the first-page title left and credits right. Separate the subtitle with one thin rule. Clear the first system’s measure number, tempo and rehearsal marks. From page two, center the running title above and page number / total pages below. The print preset uses a bold title, italic subtitle and separate opening tempo at the left. It centers the copyright and sets the page count at the right. (Plugin handles standard title frames and headers. Follow the layout for page numbering.)

## Double stops and interpart clearance

J16 · Shrink and stack the digits of non-octave double stops on the same visible centerline (J08a). For three or more pitches, use smaller digits and tighter gaps with clearance from the part above. Use the J20 abbreviation for octave double stops. (Plugin)

J17 · With stacked digits, scale and center accidentals, octave dots and sustain dashes with their note. Place shared rhythm underlines below the entire stack. (Plugin)

J16a · Convert additional voices on the same harmonica staff to digits too (D127). For matching rhythms, combine them as a stack or ⑧. For different rhythms, place them in separate rows. Keep all voices in staff notation in the staff edition. (Plugin. See known limitations when voices 3 and 4 differ rhythmically from voice 2.)

J16b · The optional Staff + Pitch Numbers command keeps native staves visible. Use sounding pitch (J01) for fixed-C digits and octave dots. Spell the five chromatic pitches as ♯1, ♯2, ♯4, ♯5 and ♯6. Repeat the sharp at every attack, even within a bar. Key signatures and previous cues have no effect. Use bare digits for naturals and preserve the original staff spelling. Leave rests and tied continuations blank and repeat digits for rearticulations. Read rhythm, articulations and dynamics from the staff. For octave pairs, label only the upper pitch with its octave dots. Omit the circled 8 and dashed line. Stack other double stops. Leave Chord and non-harmonica staves alone. Start on a shared baseline and move or shrink individual labels in tight spots to retain the original systems and page breaks. For a part with space reserved above the staff, set `harpscorePitchRowSize` (9 to 16) to align digits on one baseline per staff in each system. Clear ottava lines and text while preserving stacked pitches. If no row fits, report the first labeled bar and use the default local positioning.

J18 · In a group of four eighths that starts with 0 and continues with three sounded notes, begin the underline at the first sounded note. Keep the meter and durations even when using a 4/4 layout style. (Plugin)

J19 · In mixed harmonica Jianpu and piano staff notation, convert only the harmonica staves. Keep the piano grand staff and all native voices visible. (Plugin)

J20 · Write an octave double stop with one digit and a dashed `⑧` line with an ending hook. Place it above the digits and marks such as accents, checking each continuation over a system break. It adds the higher octave. Base digits and dots on the lower pitch. Hide 8va, 8vb and con 8va while retaining native ottava playback. Keep both sounding notes, dynamics and ties. Write both pitches in staff notation. (Plugin handles spans, continuations and clearance above other marks)

J21 · Put visible ties and slurs above their digits, keeping a shallow curve. Leave clearance at the ends, glyphs along the path and system continuations. After layout, measure clearance from digits, stacks, accidentals, octave dots and accents, and check nearby time signatures, ⑧ and the part above. (Plugin. Inspect continuations and dense passages in the render.)

J22 · Identify an unexpected dot before removing it. It may be an octave dot, augmentation dot, staccato or a stray dot from a hidden native rest. Hide only the stray dot. Preserve duration and required octave dots. (Plugin. See the known limitation on dotted rests.)

J23 · Keep the triplet bracket and numeral 3 close above the group, clear of the preceding part. (Plugin keeps the native bracket. Check crowded passages manually.)

J23a · Bracket the actual members and center the 3 over the group. Clear accidentals, octave dots and curves. Check doubtful rhythms against the source. (The plugin raises an unadjusted bracket and number together over accidentals, octave dots and accents. Verify membership and clearance.)

J24 · Put more bars in systems with sustained notes and fewer in dense passages. When one page is crowded and its neighbor sparse, regroup according to phrases, the actual rhythms and page turns. Rebuild the overlay after line breaks change. (Manual system breaks, plugin rebuild)

J25 · When tuplets, accents and octave lines coincide, increase interpart space only in that system. (Manual)

## Manual steps superseded by the plugin

J27–J31 formerly required manual curve control points, horizontal positioning of circled ⑧, continuing segments, dense dynamics and adaptive staff spacing. The plugin now measures and handles them after layout. See the [Jianpu conversion plugin](../engraving/jianpu-plugin.md). For remaining collisions, check known limitations before making and documenting local adjustments.

J32 · Keep dynamics and hairpins associated with their part, just below its lowest content. Resolve collisions between adjacent parts by adding space only between those two parts in the affected system. System heights can vary with their contents. (Plugin handles dynamics and hairpins)

J32a · Apply the same principle to text such as cresc. and dim. Place chord harmonica dynamics beside the symbols under J10. (Plugin handles dynamics. Expression text is manual.)

J32b · Leave a gap between a hairpin and a dynamic such as pp at either endpoint on the same staff. Trim only the visible line. Preserve direction, musical endpoints, dynamics and playback. Check the first and last segments separately across systems. Warn when the line is too short. (Plugin)

J32c · Leave extra space between mf or mp and the digits, lower octave dots or underlines above. When the dynamic sits beside a chord symbol, lower both together and keep them level. (Plugin)
