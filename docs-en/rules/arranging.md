---
title: Arranging and playability
summary: Keep phrases and grooves intact and write playable parts for each harmonica.
---

# Roles and playability in a harmonica ensemble

For tone, attacks, vibrato or rhythmic techniques on chromatic, bass and chord harmonicas, see A17–A28 in [Harmonica tone and technique](harmonica-performance.md). Evaluate teaching methods, instrument construction, personal profiles and playback implementations separately.

## Beginner solos and duets

A01 · Give beginners the singable main melody. The accompaniment can take fast ornaments and instrumental runs while keeping the tune recognizable and preserving its phrasing. A player with two months of experience need not play every sixteenth note from the original.

A02 · Keep each complete phrase with the same player. Choose handoffs by breath, cadence, response and register. Avoid automatic four-bar alternation and repeated two-beat exchanges within a phrase.

A03 · A duet can use melody, call and response, harmony or brief overlaps. Put both harmonicas in one score for straightforward ensemble reading. Deliver a full score with piano or separate parts when requested.

## Quintets

A04 · The project’s optional default quintet uses three chromatic harmonicas, double bass harmonica and chord harmonica. Other ensembles may differ. Reassign countermelodies, inner voices and rhythm for the quintet without carrying over the duet’s melody handoffs by default.

A05 · The chord harmonica often supplies percussion and groove and can take repeated string rhythms. Use downbeats, offbeats, syncopations, fills and space according to the source and phrase. Avoid a fixed offbeat or isolated chords throughout the piece. A drum-like role does not imply swing. Preserve the original rhythm where it is already correct. Normally sustain to the next attack or the actual release. Avoid mechanically writing a sixteenth note plus a sixteenth rest for every short note. Distinguish ordinary beats, light attacks and selected accents. Verify notation and native playback under V17–V19.

A06 · If only fragmented rests follow a short bass note, it may be sustained to the next event or a reasonable breath point. Keep grooves such as 3+3+2. Sustain does not require turning every note into a two- or four-beat value. Preserve necessary rests and the intent of staccato.

A07 · Show the chord symbol at every bar start and at any beat where the harmony actually changes. Omit redundant symbols within the same bar. Show changes during rests on their actual beat. Give chord symbols and dynamics separate positions.

A07a · Use one-line rhythmic staff notation for chord harmonica, with a two-bar percussion clef (PERC), no key signature, up-stems and all reed pitches on the line. Place the notehead, chord symbol and dynamic in that order from top to bottom (J10). Use the lowest chord symbol in that part as the reference for a separate dynamics lane. Up-stems keep the symbols close to the noteheads. Add staff clearance in the affected system when upward beams need it. Select the Large diamond group for filled slashes on quarters and shorter values and upright open diamonds on half and whole notes. Every reed keeps its pitch, duration and velocity for playback (A16). MuseScore’s cross notehead also sets DEAD muting on non-percussion staves, so use another notehead and verify DEAD is false on every note. Jianpu still uses x and X (J09).

A07b · Retain existing slash sizes. When replacing cross or conventional heads on a one-line rhythm staff, use the score’s small notehead scale (often 70% or 60%) for short values as needed. Keep the staff at its original size. Match the head group and size of hidden playback reeds to the visible note so the stem meets the tip. For a clef and head change alone, preserve stem direction and symbol placement. Compare rendered measure ranges on each system and page. Restore breaks where needed and inspect the joins (V18a).

## Ranges and listening checks

A08 · Record the actual model and sounding range of each instrument. Check the player’s double bass harmonica before applying any display range. Use 8va for readability and verify sounding pitch separately.

A08a · Treat the double bass harmonica clef and its octave-reed timbre separately. Under the skyhong profile, always use the bass F clef with an 8 below. The sounding fundamental is an octave below the same position in ordinary bass clef. This specifies neither an F pitch nor a second 8vb for the part. Verify source sounding pitches first, then coordinate staff position, clef and transposition so the bass is lowered only once. Jianpu keeps its own octave-dot reference.

A08b · In this profile, each double bass note sounds both the fundamental p and the upper octave p+12. The upper layer is 10 dB quieter than the fundamental. Both start and end together and follow the same ties, articulations and dynamics. A tie across a barline has no new attack. This is octave-reed timbre, so it requires neither a written double stop under A14 nor a circled ⑧ in Jianpu. Use a patch that already contains both reeds or a separate playback layer. Check the patch before adding an octave. The −10 dB specifies relative audio gain, not a MIDI velocity adjustment. Linear amplitude gain is 10^(-10/20) ≈ 0.316. Keep the original fundamental events, record any added timbre layer separately and verify under V23. Check other models or profiles independently.

A09 · Listen for the timing of attacks and accents. A slow sample onset can make playback sound late. Check its envelope before touching properly timed score notes.

A10 · Source fidelity and beginner difficulty can conflict. Document which parts were simplified, which notes moved to accompaniment and which passages moved to easier registers. Label creative changes as adaptations.

## Part handoffs and double stops

A11 · A pickup belongs to the phrase it leads into. Read the complete melody and surrounding harmony before dividing parts. The first player can finish a long ending, while the next player takes both the pickup and its arrival. Avoid splitting a phrase at barlines, fixed four-bar intervals or arbitrary half-bars. A tied note crossing the barline must keep its original attack.

A12 · The two chromatic players in a quartet need more than turns playing melody while the other rests. Check the source’s inner voices, countermelodies, fills and rhythms. The part handing off the melody may retain a lighter connecting line. Keep distinct roles, registers and dynamics. Do not mask omissions with more parts or large stretches of parallel harmony. Record countermelodies absent from the source as adaptations.

A13 · Octave, fifth and third double stops can reinforce cadences, responses or accompaniment. Record the exact model and tuning. Verify that both pitches are available in separate holes with the same breath direction and slide position. For nonadjacent holes, list which intermediate holes must be blocked. Confirm player ability. A tongue-blocked double stop is more demanding than a beginner’s single note.

For standard C solo tuning on a 16-hole chromatic, C4–E4 blows through holes 5 and 6, E4–G4 through 6 and 7, D4–F4 draws through 5 and 6, and F4–A♭4 blows through 6 and 7 with the slide in. C4–G4 blows through 5 and 7 with hole 6 blocked. G4–B4 needs opposite breath directions and F♯4–A4 needs different slide positions. Piano voicings cannot be transferred directly. See page 1 of the [Suzuki SCX-64 hole chart](https://csj-concierge.com/suzukimusic/uploads/products_pdf/13/5bee70fd289e213.pdf). Verify other tunings separately. `tools/chromatic.py` checks reed availability for this tuning. Player testing is separate.

A14 · When adding a double stop, preserve the original note’s onset, duration, velocity and tie. Any extra note follows the full tie chain from the actual attack, with no new attack at a barline. Native playback, staff notation and Jianpu must represent the same sounding pitches. Write both pitches of an octave double stop in staff notation. Use one digit and an explicit octave double-stop mark in Jianpu when appropriate. Keep the second sounding pitch and avoid substituting a transposing 8va. Write the other double stops pitch by pitch under J20.

A15 · In a solo with piano, give the harmonica the complete melody. Distribute source bass, offbeat chords, inner voices and fills between the pianist’s hands. Retain the original piano material rather than treating a bass/chord harmonica reduction as its source. Where sustained voices overlap chord attacks, use separate native voices to preserve their durations and avoid reattacking notes at each vertical slice. Document retained source material and new adaptation separately. Reassigning the hands should keep the original pitches.

A16 · Distinguish a chord harmonica’s rhythm marks, chord symbols and sounding reeds. Confirm sounding pitches from the player’s model, inversion and absolute octave. A one-line staff’s default percussion sound cannot substitute for the chord. If four physical positions each use octave reeds, keep all eight sounding events, including unisons. Avoid deduplication and automatic root-position voicing. The founder’s Suzuki setup is profile-specific.
