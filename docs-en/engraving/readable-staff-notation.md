---
title: Readable staff notation
summary: Use documented notation practice to check meter, voices and layout. Keep performance timing distinct from written rhythm.
---

# Readable staff notation

These rules apply to piano and other staff notation. Make meter, phrases and independent lines easy to follow. Performance timestamps are source evidence for the transcription. The links document notation conventions. HarpScore's workflow and checks are identified separately. Rules in the J series apply to Jianpu.

## Establish musical time before choosing durations

N01 · Record meter, counting beat, subdivision, tempo marking unit and pickup separately. A 6/8 bar typically has two dotted-quarter beats. Distinguish quarter-note tempos in 4/4 from half-note tempos. When reconstructing from MIDI, prioritize source rhythm and phrase accents over an automatic beat estimate. Test representative phrases at half and double speed and record the evidence for your beat unit before changing meter. [Open Music Theory: Meter and time signatures](https://openmusictheory.github.io/meter.html)

N02 · Small onset differences, rubato, ritardandos, rolled chords and pedal tails do not automatically become thirty-seconds, sixty-fourths, tuplets or long chains of ties. Establish the phrase’s ordinary rhythm first, then compare original onsets. Show rolls as arpeggiations or clear sequential notes where appropriate. Preserve syncopation, ornamentation and repeated attacks when simplifying notation. This is a HarpScore transcription workflow.

## Make the beat visible

N02a · Check for triplets, mixed tuplets, pickups and ornamental runs before choosing a reconstruction grid. A binary grid can miswrite a quarter-note triplet as two dotted eighths and an eighth. Closely spaced pitches can be successive chromatic passing notes. Keep the original timing of each note and read it with surrounding arrivals and source notation. Document discrepancies between the source edition and the specified performance. Identical pitch order, MIDI files or native files do not establish the correct reading.

N03 · Beam by beat and subdivision, using dotted beats in compound meter. Ordinary eighths in 4/4 may be grouped by beat or half bar. Avoid arbitrary beams across the boundary of beats two and three. Longer customary groups also occur in 2/4 and 3/4. Be consistent for equivalent figures within the ensemble. [Open University: Grouping and beaming notes](https://www.open.edu/openlearn/history-the-arts/music/an-introduction-music-theory/content-section-3.6)

N04 · For syncopation across a strong beat, use ties to show the beat, especially beat three in 4/4. Ordinary on-beat half, dotted-half and whole notes can stay intact. Familiar short syncopations may read better with fewer symbols. Judge them by style and local practice. Do not reattack a tied note. [Berklee: Imaginary Barlines](https://online.berklee.edu/takenote/imaginary-barlines/) and [Puget Sound: Common Rhythmic Notation Errors](https://musictheory.pugetsound.edu/mt21c/CommonRhythmicNotationErrors.html)

N05 · A dot adds half the undotted value. Ties sustain identical pitches and slurs show phrasing or technique. Follow ties across measures to the actual release. If only selected chord tones continue, tie them individually and leave the other tones’ onsets and lengths intact. Consider clearer ties for complicated multiple dots while preserving total duration. [Open University: Dots and ties](https://www.open.edu/openlearn/history-the-arts/music/an-introduction-music-theory/content-section-3.5)

N06 · Spell rests to show meter. Two silent beats after beat one in 3/4 are usually two quarter rests. The half-bar rest in 4/4 can be combined, but rests on beats two and three should not be merged across the midpoint. Group smaller gaps by subdivision. Use full-measure rest conventions for entirely silent bars. [Open University: Grouping rests](https://www.open.edu/openlearn/history-the-arts/music/an-introduction-music-theory/content-section-4.2)

## Keep melody and accompaniment continuous

N07 · Add voices for independent rhythms. Usually use up-stems for the upper voice and down-stems for the lower. Notes with the same onset and release may share a chord even in distinct registers. Keep the independent duration of a held melody over a moving inner line. Omit unnecessary rests in an inactive auxiliary voice while keeping each active voice’s time complete and easy to follow. [MuseScore: Working with multiple voices](https://handbook.musescore.org/basics/working-with-multiple-voices)

N07a · Before cleaning up gray rests, identify auxiliary import rests, required main-voice structure and truly extra empty bars. MuseScore can remove redundant auxiliary rests, while voice 1 needs complete timing. Turning off Show Invisible only hides editor hints. After actual deletions, compare cumulative onsets, note lengths and ties for all voices, save and reopen. Check that no later notes moved earlier. Before removing empty measures at the end, check holds, pedals, repeats and ending marks.

N08 · Lay out piano on two staves according to musical lines and real hand assignments. Middle C is only one point of reference. Check held bass, broken chords and melody separately. Pedal resonance does not require every key to stay depressed. Document your reconstruction of finger lengths and pedaling while retaining original performance data. For wide spans, check rolls, crossings and redistribution between hands.

N08a · Distinguish hand, logical voice and displayed staff. Keep simultaneous attacks played by different hands on separate stems as needed. Keep figures by the same hand together across middle C. A cross-staff note stays in its original voice and displays on the other staff. Retain cross-staff beams for connected short notes where the beat and values support them. Use voices, stems and hand indications as needed for quarters and longer. In MuseScore a cross-staff move affects the whole chord. Split chords between independent voices first when the hands share them. [MuseScore: Cross-staff notation](https://handbook.musescore.org/idiomatic-notation/keyboard/cross-staff-notation)

N08b · Check simultaneous span and note count, motion between positions, notes still held and continuity of melody and accompaniment. An octave is a conservative screening threshold. Judge other spans by playing level and explicit plans for rolled chords, pedal or redistribution. Check finger holds when source duration includes pedal resonance. Simultaneous spans within an octave do not establish playability. Put necessary hand changes at recognizable phrase or figure boundaries.

N08c · Inspect cross-staff beams, stems and curves at high magnification in the normal renderer. Confirm that they connect the same figure and make the hand recognizable, while clearing other voices’ notes, accidentals and dynamics. Adjust local spacing, stems and beams if needed and recheck neighboring systems. The cross-staff property alone cannot verify rendering. [LilyPond: Common notation for keyboards](https://lilypond.org/doc/v2.24/Documentation/notation/common-notation-for-keyboards)

N09 · For extended high or low passages, compare clef changes with 8va or 8vb. A brief excursion may need neither. Give octave lines complete phrases and clear endings. Verify sounding pitch to prevent double transposition. Choose key signatures and accidental spelling by local key and line. Identical pitches may produce difficult enharmonic spellings. Inspect both concerns in the actual edition.

N09a · Change a medley’s key signature when the new key takes effect, including pickups or transitions that modulate early. Use local accidentals for brief departures and keep the key signature when consecutive songs share a key. Check both piano staves, enharmonics, required naturals and accidentals on ties across barlines. Keep sounding pitch when updating keys and spelling. Document evidence for titles, transitions and keys independently.

## Lay out for reading

N10 · Spacing reflects duration and the visible room needed by stems, accidentals, dots, ties, text and barlines. Keep rhythmic alignment across staves. Fix local congestion before increasing system gaps. A single collision calls for local space. [LilyPond: Optical spacing](https://lilypond.org/doc/v2.26/Documentation/essay/optical-spacing)

N11 · Break systems by phrase, recurrence, transition and density. Avoid compressing difficult material into a fixed four-bar grid or stretching an overlong final system. Place titles, section labels, tempos and key changes where they take effect. A medley transition may span barlines and should keep its actual timing. Side-by-side browsing is a preview setting independent of paper orientation.

## Verify the actual score

N12 · Read the opening pickup, quickest subdivisions, syncopations, held independent notes, transitions, high register and ending. Check whether a player can count the beats, follow the tune and tell when to release or switch hands. Report musical accuracy, clear notation, collision clearance and player testing separately. Inspect actual rendering after normal save and reopen in MuseScore. Correct bar durations alone do not establish readability.

## Source scope

The linked materials were consulted between 2026-10-31 and 2026-11-01. This chapter summarizes concepts and links to the originals. Their score examples, images and complete third-party works are outside the project’s MIT license. N02, N08, N08b, N09, N11 and N12 are HarpScore workflow and verification requirements. Other conventions have stylistic exceptions.
