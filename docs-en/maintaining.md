---
title: Maintenance and releases
summary: Maintain the shared rules, portable packages and release process.
---

# Maintain HarpScore

## Purpose

HarpScore provides automatic Jianpu engraving for MuseScore and an arranging skill that agents can read, follow and test. The website compares matching passages and provides the plugin, skill and rules. The plugin and agent use the same engraving specification.

## Canonical sources

The root `SKILL.md` directs progressive reference loading. The `docs/` tree holds the complete rules, `profiles/` holds optional preferences, and the decision log records changes and superseded requirements. Layouts come from verified reference files and shared assets extracted from them. Use available tools to inspect the actual reference and new score in MuseScore. Use the requested music for the trial.

The build produces the website, bilingual plain-text references, the agent kit and installable skill from these files. The checkout, skill ZIP and website should refer to the same rule revision. Every resource the skill needs must be available in the checkout.

## Where files belong

- Put new chapters into `docs/` by section (guide, rules, engraving or history). Set `title`, `order` and `summary` in frontmatter. The handbook, plain-text reference and downloads pick them up automatically.
- Start rule definitions with an ID and middle dot, such as `J08a · …`. This creates anchors and index entries and links mentions to their definitions. Keep published IDs stable.
- Keep English website translations in the `docs-en/` with the same Markdown path and rule IDs. Update both versions when the canonical rule changes.
- Put each showcased piece in `pieces/<id>/`: `piece.json` describes editions and files, `README.md` records production and verification scope, `source/` contains source events and arrangement plans, and `build/` contains piece-specific generators. Use `scores/`, `events/`, `previews/` and `images/` for outputs. Keep piece-specific scripts out of `tools/`.
- Put work-independent, installable tools in `tools/` and repository maintenance scripts such as packaging in the [repository’s scripts directory](https://github.com/skyhong2002/harpscore/tree/main/scripts).
- Put shared layouts in `layouts/` with source hashes in `provenance.json`.

## Changing a rule

Record instrumentation, profile, rule ID, reproducible location and intended effect. Compare the actual selected reference and user piece. Use licensed or minimal examples for public data. Distinguish reusable musical decisions, preferences, work-specific cases and environment issues. Retain historical decisions and track which remain active.

For layout changes, preserve musical data for a before/after check. For musical changes, list them explicitly. Verify syntax, rendering, application opening and playback separately. Trial dense and failure-prone passages before completing the work.

## Prototypes and future tools

The [Jianpu plugin](engraving/jianpu-plugin.md) builds the overlay from native pitch, onset, duration, velocity and part. Fix output through the plugin and tests in `plugins/HarpScore/jianpu-core.js` and related code. Avoid hardcoding coordinates from one piece.

The skill can use other agent tools without an adapter. Do the work with available tools and report limits honestly.

## Release

Use the existing Scores gallery. The 2026-10-31 publication decision limits the gallery to works with HarpScore production records and actual first-page renders for every listed edition. Exclude raw sources, basic imports, administrative files and generic trials. Mark candidate arrangements and pending listening review accurately. Each staff or Jianpu edition needs a preview of its own notation.

The public catalogue is the website’s arrangements data. Record SHA-256 for the production record, score and preview. Keep private path mappings outside the checkout. Render a preview from a PDF only if it can be matched to the active native score. Otherwise use the current score. Large editable works go in a separate GitHub Release. Music and preview rights are independent of the site’s MIT license. Record license scope per work. Keep third-party scores out of skill installation packages. A publication instruction for current works does not authorize new local files.

The repository and original content use MIT. Astro and the [packaging script](https://github.com/skyhong2002/harpscore/blob/main/scripts/package.py) build Pages and downloadable packages from the same commit. Set the version only in the root `VERSION`. Before release, run tests, verify relative references and packages, inspect the site and check published pages. Score images retain the terms in their respective notices.
