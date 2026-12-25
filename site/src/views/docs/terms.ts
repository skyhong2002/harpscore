import type { Locale } from '../../lib/i18n';

/** The site says 外掛 for a MuseScore plugin. Chapters keep their source wording, 插件. */
export function siteTerms(text: string, locale: Locale) {
  return locale === 'en' ? text : text.replaceAll('插件', '外掛');
}

/** Whether a text shown as written needs the note that both words mean the same. */
export function usesSourceTerm(text: string | undefined, locale: Locale) {
  return locale !== 'en' && Boolean(text?.includes('插件'));
}
