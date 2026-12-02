import { getCollection, type CollectionEntry } from 'astro:content';
import type { Doc } from './site';
import type { Locale } from './i18n';

type Translations = Map<string, CollectionEntry<'docsEn'>>;

export async function localizedChapters(locale: Locale): Promise<Translations> {
  const english = locale === 'en' ? await getCollection('docsEn') : [];
  return new Map(english.map((entry) => [entry.id, entry]));
}

export function docCopy(doc: Doc, translations: Translations) {
  return translations.get(doc.id)?.data ?? doc.data;
}
