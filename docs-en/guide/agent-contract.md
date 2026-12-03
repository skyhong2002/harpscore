---
title: Agent contract
summary: Requirements for arranging, verifying and delivering a score.
---

# Agent contract

HarpScore is primarily for AI agents. Humans can read the same materials. An agent uses the rules to make a trial, find problems and fix them.

## Classify the work before editing

G01 · Follow the current user instructions first, then decisions for the work, the selected personal profile and general defaults. When the user revises a requirement, apply the latest decision. Preferences remain optional defaults.

G02 · Read the sources before arranging. Before layout changes, freeze musical events for comparison. Keep composition intact when changing line breaks, fonts or displayed pitch ranges.

G03 · “Edit the score” is an execution request. Inspect the existing master, verified editions and open items and apply the requested correction. Ask only for missing critical information and continue independent work while waiting.

G04 · Use a representative trial with dense sixteenths, dotted rhythms, syncopation, holds, accidentals and handoffs. Check the normal application render before applying changes to the whole piece. Complete the requested work after the trial.

G05 · Verify actual line endpoints, glyphs, underlines and chord and dynamic boundaries. Inspect the new render after changes. Use evidence from the current file and edition.

G06 · Rebuild Jianpu from native notes using the [Jianpu conversion plugin](../engraving/jianpu-plugin.md) after note edits. Avoid moving overlay digits or underlines by hand. Use `verify` to confirm sounding events stayed unchanged. Document intentional shortening for breath as a musical change.

G07 · Distinguish slow patch attacks, mix balance and genuinely incorrect onsets. Identify which layer each change affects.

G08 · Keep the editions required for the request and back them up before reorganizing. Preserve other works, user edits and application preferences. Diagnose export failures before considering a reinstall.

G09 · Report syntax validation, successful opening, actual rendering, process exit, listening and public availability as separate evidence. Identify any blocked check.

G10 · Record reproducible problems as small cases. Put general rules in the handbook, ensemble preferences in profiles, and measure-specific fixes in the piece record. Avoid hardcoding positions across a piece.

## Delivery record

Record source version, profile, instruments and ranges, music and layout edits, editable files, render and playback checks and outstanding items. Prepare separate parts or upload to a messaging service only when requested.
