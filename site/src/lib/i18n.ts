import { getRelativeLocaleUrl } from 'astro:i18n';

export const locales = ['zh-Hant', 'en'] as const;
export type Locale = typeof locales[number];

export function localize(current: string | undefined) {
  const locale: Locale = current === 'en' ? 'en' : 'zh-Hant';
  const t = <T, U>(zh: T, en: U): T | U => locale === 'en' ? en : zh;
  const page = (path = '') => pageUrl(locale, path);
  const doc = (id: string) => page(`docs/${id}/`);
  return { locale, t, page, doc };
}

export function pageUrl(locale: Locale, path = '') {
  const suffixStart = path.search(/[?#]/);
  const route = suffixStart < 0 ? path : path.slice(0, suffixStart);
  const suffix = suffixStart < 0 ? '' : path.slice(suffixStart);
  return getRelativeLocaleUrl(locale, route) + suffix;
}

export function siteRoute(pathname: string) {
  return pathname
    .slice(import.meta.env.BASE_URL.replace(/\/$/, '').length)
    .replace(/^\/+/, '')
    .replace(/^en(?:\/|$)/, '');
}
