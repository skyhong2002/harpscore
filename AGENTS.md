# HarpScore agent entrypoint

HarpScore is an agent skill and shared knowledge base for serious harmonica arranging and Jianpu engraving. The website is a distribution surface, not the product's primary intelligence. Read `SKILL.md` for conditional reference loading.

## When making music

Choose the handbook language from the user’s request or stated preference. Use `docs-en/` for English and `docs/` for Traditional Chinese. For each chapter path below, switch the prefix to match the chosen language. The filenames and rule IDs match, and both sets are available offline.

Read `docs/guide/agent-contract.md`, `docs/guide/workflow.md` and `docs/rules/arranging.md`. For Jianpu, convert with the HarpScore plugins (`docs/engraving/jianpu-plugin.md`); `docs/rules/jianpu.md` is their specification. Use the chosen profile. To reuse the founding user's style read `docs/history/preferences.md`; use `docs/history/conversation-decisions.md` to resolve superseded requirements. Before delivery read `docs/rules/verification.md`.

Keep performed pitch, onset, duration and velocity unchanged for layout-only tasks. Preserve phrases in beginner duets, Bass grooves and Chord's rhythmic role. Validate the actual renderer, not only logical grouping. Rerun the Jianpu plugin after note edits instead of editing its overlay by hand. Follow `docs/guide/tryout.md`: inspect the actual selected reference, copy its verified layout, then check representative passages from the requested piece. Do not generate an original four-bar exercise.

Teaching content must use general principles, without requiring a named composition as an example. Keep composition-specific details in piece records or the historical ledger; preserve the work gallery and source/license attribution.

For instrument tone and articulation, read `docs/rules/harmonica-performance.md`; for sampling or playback resources, read `docs/guide/sound-sampling.md`. DMing Studio caption sources are indexed in `docs/history/dming-studio-sources.md`. Keep caption evidence, audio analysis, synthesizer checks and actual listening distinct; preserve naturally sampled octave content without duplicating it.

## When maintaining this repository

Read `docs/maintaining.md`. `SKILL.md`, `docs/`, `docs-en/`, profiles and original fixtures are canonical. Build creates the website and portable skill ZIP from them. Keep references relative and runnable after installation. Do not add a fake transcription engine, fabricate verification or substitute stale score thumbnails.

The current naming is HarpScore (display), harpscore (repository and skill). Keep user requests, profiles and piece-specific exceptions distinct. The decision ledger preserves the history; the current contract selects which decisions to execute.

Preserve unrelated works and unsaved changes. Discover local MuseScore capabilities before exporting; do not repeatedly spawn a known crashing converter or suppress OS crash reports. Export pauses apply to their task, not every user forever.

Public source uses MIT. Do not commit credentials, private paths, unrelated chats or third-party editable scores/audio. User-authorized demo images in the website's Summer images (see their [NOTICE](https://skyhong2002.github.io/harpscore/images/summer/NOTICE.md)) are a specific presentation exception with separate attribution/license scope. They do not grant permission to distribute the underlying music as MIT.
