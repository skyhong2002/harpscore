import type { Doc } from './site';
import type { Locale } from './i18n';

const chapters: Record<string, [title: string, summary: string]> = {
  'guide/agent-contract': ['Agent contract', 'Requirements for arranging, verifying and delivering a score.'],
  'guide/workflow': ['Starting with a new piece', 'Verify the sources and work through the arrangement and engraving of a complete piece.'],
  'guide/starting-a-piece': ['Ensembles and notation profiles', 'Choose a starting layout for the ensemble and notation, then establish and verify the music.'],
  'guide/layout-assets': ['Layout assets', 'Find styles and staff templates by ensemble and notation.'],
  'guide/tryout': ['Layout tryout', 'Check the selected reference layout and render representative passages from the piece at hand.'],
  'guide/sound-sampling': ['Harmonica sampling and playback', 'Trace sound candidates to their videos, captions and recordings. Verify samples, pitch, technique and MuseScore playback independently.'],
  'rules/arranging': ['Arranging and playability', 'Keep musical phrases and grooves intact and write playable parts for each harmonica.'],
  'rules/jianpu': ['Jianpu rules', 'The layout and notation specification for the harmonica Jianpu plugin.'],
  'rules/harmonica-performance': ['Harmonica tone and technique', 'Use the sound and techniques of chromatic, double bass and chord harmonicas to inform arranging and verify playback.'],
  'rules/source-verification': ['Source and instrumentation checks', 'Verify the original source, the transcription and any changes in instrumentation separately.'],
  'rules/verification': ['Verification and delivery', 'Check the music, rendered pages and delivery evidence. Build the Jianpu overlay with the plugin.'],
  'engraving/jianpu-plugin': ['Jianpu conversion plugin', 'Convert harmonica staff notation to fixed-C Jianpu in MuseScore 4.7 and rebuild it after note edits.'],
  'engraving/engraving-diagnostics': ['Engraving diagnostics', 'Inspect collisions, wide measures and known limitations in MuseScore. Verify the render again after adjustments.'],
  'engraving/readable-staff-notation': ['Readable staff notation', 'Use documented notation practice to check meter, voices and layout. Keep performance timing distinct from written rhythm.'],
  'engraving/musescore-adapter': ['Working with MuseScore', 'MuseScore setup, playback and native score writing outside the Jianpu overlay workflow.'],
  'history/preferences': ['User preferences', 'Optional preferences for arranging, Jianpu and delivery.'],
  'history/conversation-decisions': ['Decision history', 'A record of past decisions and the corrections that superseded them.'],
  'history/dming-studio-sources': ['DMing Studio sources', 'Sources, timestamps and scope for nine harmonica lessons, with sampling verification tracked separately.'],
  maintaining: ['Maintenance and releases', 'Maintain the shared rules, portable packages and release process.'],
};

export function docCopy(doc: Doc, locale: Locale) {
  const english = locale === 'en' ? chapters[doc.id] : undefined;
  return english ? { title: english[0], summary: english[1] } : doc.data;
}
