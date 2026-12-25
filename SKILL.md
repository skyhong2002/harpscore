---
name: harpscore
description: Automatically engrave harmonica Jianpu from native MuseScore scores, verify rendering and playback, and create playable harmonica arrangements. Use for Jianpu conversion, layout repair, ensemble arranging, or harmonica-specific performance and sound.
---

# HarpScore

HarpScore converts native MuseScore harmonica staves to fixed-C Jianpu, fits the visible marks and spacing, and supplies tools to verify the result. The agent skill also covers playable harmonica arranging, including instrumental roles, profiles and rendering checks.

## Load only the needed references

Choose the handbook language from the user’s request or stated preference. Use `docs-en/` for English and `docs/` for Traditional Chinese. For each chapter path below, switch the prefix to match the chosen language. The filenames and rule IDs match, and both sets are available offline. [Open the English agent contract](docs-en/guide/agent-contract.md) or the [Traditional Chinese agent contract](docs/guide/agent-contract.md).

- Always: `docs/guide/agent-contract.md`, `docs/guide/workflow.md`, `docs/rules/arranging.md`.
- Harmonica tone, articulation or ensemble playback: read `docs/rules/harmonica-performance.md`. For SoundFont/VST choices or audio sampling also read `docs/guide/sound-sampling.md`; teaching videos and caption evidence are indexed in `docs/history/dming-studio-sources.md`.
- Jianpu: produce it with the HarpScore plugins, not by hand. Read `docs/engraving/jianpu-plugin.md`: run HarpScore Ensemble when the parts are not harmonica instruments yet, then HarpScore Jianpu (or `python3 tools/harpscore_jianpu.py convert staff.mscz numbered.mscz`, which also runs `verify`). Rerun it after any note edit; it rebuilds the overlay. `docs/rules/jianpu.md` is the plugin's specification; only items marked Manual (人工) and the plugin's known limits need your judgement. Use the chosen profile in `profiles/`.
- For handwritten pitch numbers above visible staves, use HarpScore: Staff + Pitch Numbers or `python3 tools/harpscore_jianpu.py convert staff.mscz annotated.mscz --pitch-labels` (J16b). Start from the staff score. For dense parts use the CLI with Poppler's `pdftoppm` and inspect the rendered numbers, octave dots and original system breaks.
- Rendered collisions: follow [Jianpu inspection](docs/engraving/jianpu-collisions.md) or the [English guide](docs-en/engraving/jianpu-collisions.md). Run `python3 tools/harpscore_jianpu.py inspect numbered.mscz audit` on a saved HarpScore overlay. Use `--rebuild` on a source copy to render both editions and require identical native events and MIDI. Read the warnings, inspect every page and confirm the marked crops before delivery. Keep all generated evidence private.
- Reusing the founding user's style: `docs/history/preferences.md` and `profiles/skyhong.json`.
- Resolving an old contradictory instruction: `docs/history/conversation-decisions.md`. Later explicit corrections supersede earlier requests; do not average contradictory instructions.
- MuseScore editing/export: `docs/engraving/musescore-adapter.md`. Machine-specific constraints are conditional.
- Staff notation or performance-MIDI reconstruction: `docs/engraving/readable-staff-notation.md`; establish meter and musical voices before quantizing or changing beams. For a medley, identify constituent melodies and transitions under W02a before naming sections.
- Re-engraving or checking another edition: `docs/rules/source-verification.md`; a transcription table is an intermediate, not independent proof of the original scan.
- Starting a new piece: `docs/guide/starting-a-piece.md`. Select layout assets by instrumentation and notation, then establish music from the current task’s verified source. Check the selected assets’ provenance and verification scope; no named composition is a required teaching example or starting score. After editing notes, rerun the Jianpu plugin to rebuild the numbered edition.
- Before delivery: `docs/rules/verification.md`.
- First use or changed renderer/font: `docs/guide/tryout.md`; open the actual selected reference in MuseScore, reuse its matching layout and inspect representative passages from the requested piece. Do not create an original four-bar exercise or treat a substitute exercise as evidence for the selected layout.

Teaching references describe reusable methods by instrumentation, notation and verification needs. Keep composition-specific instructions in the piece record or historical ledger; display works and provenance are optional resources, never required teaching examples. Historical decisions explain changes; execute the current rules and selected profile.

## Non-negotiable checks

Separate source transcription, musical adaptation, notation respelling and layout. A layout-only request preserves performed pitch, onset, duration and velocity. A new musical change needs a stated musical reason or user request.

For skyhong's Double Bass harmonica, use a bass F clef with 8 below in staff notation, with no duplicate octave transposition. Playback combines each low fundamental with its upper octave at -10 dB relative gain, synchronized through ties and dynamics. Treat this as an octave-reed timbre, not an extra written double stop; avoid duplicating a layer already in the sound. Decibels are not MIDI velocity offsets. Read A08a–A08b and V23; verify sounding pitch and the actual playback separately.

Treat pickups and their arrivals as one phrase when assigning parts. A quartet's non-leading wind still needs source-aware inner lines, fills or accompaniment, not only rests. For octave/fifth/third double stops, verify the actual hole pair, common breath and slide state; record tongue blocking. Read A11–A14 in `docs/rules/arranging.md` before using them.

For solo with piano, keep the wind's full melody and score the piano as a grand staff with independent voices where notes overlap. Do not reuse a bass-harp/chord-harp reduction as if it were the original piano accompaniment. A mixed numbered-wind/native-piano score must switch notation per staff, preserve every piano voice and verify the first-page meter/tempo clearance too.

Keep phrases intact in beginner duets; do not hand off mechanically every four bars. Extend Bass notes into unnecessary tiny rests without flattening grooves such as 3+3+2. For Chord staff notation use a one-line staff with the two-bar percussion clef and Large diamond heads. Match hidden reed heads to keep stems attached and preserve existing breaks (A07a–A07b, V18a). Chord carries varied rhythmic and string-ostinato roles; its symbols follow harmonic time independently of its attacks. Review full written values, audible playback and selective accent contrast under V17–V19. Keep redundant reading advice and production notes off the score (V20).

The Jianpu plugin handles digits, octave dots, underlines, stacked and octave (⑧) double stops, ties, articulations, Chord x/X and symbols, dynamics and spacing. Conversion and rebuild automatically fit standard title frames, digit accidentals, quarter-beat columns and hairpin ends. Check the saved result under V28. Use `verify` to compare native musical events. Apply notation or layout fixes to the native notes or the plugin so the next rebuild carries them forward. Inspect system and page breaks (J12–J13, J24), the placement of hairpins and expression text, dense tuplet brackets and the known limits in the plugin guide. Preserve fixed-C versus movable-do choice.

For the skyhong profile, keep the number of systems consistent across ordinary full pages of the same edition. Choose the target for the notation and instrumentation; this does not require equal bars per system. Only verified space needs from unusual notation justify fewer systems on an ordinary page. In all-Jianpu quintets, reserve the first system position for the title and align the four opening systems with systems two through five of a full second page (J13). Keep incomplete final pages top aligned. Check actual page-by-page system counts and document exceptions under V21.

Preserve unrelated works and unsaved changes. Record editable-score work, PDF/audio export and cloud delivery separately, and respect the current task's pauses. Actual GUI screenshots plus normal save/reopen can verify local rendering without PDF or audio exports. Discover actual local MuseScore capabilities before conversion; stop and diagnose a failed export instead of repeatedly spawning converters. A file's existence does not prove clean export, correct rendering or verified playback.

Deliver only requested editions. Report what was checked and which checks still lack evidence. Do not claim automatic transcription, an installed generic engraving engine or a successful MuseScore trial unless actually performed.
