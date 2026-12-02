import type { Locale } from './i18n';

const notation = {
  staff: ['五線總譜', 'Full score in staff notation'],
  numbered: ['簡譜總譜', 'Full score in Jianpu'],
  'numbered-wind-and-staff-piano': ['口琴簡譜＋鋼琴五線譜', 'Harmonica in Jianpu + piano in staff notation'],
} satisfies Record<string, [string, string]>;

const english = new Map(Object.entries({
  '簡譜總譜': 'Jianpu score',
  '五線譜總譜': 'Staff score',
  '五重奏': 'Quintet',
  '影片曲式候選': 'Arrangement draft based on the video form',
  '獨奏': 'Solo',
  '二重奏': 'Duet',
  '四重奏': 'Quartet',
  '影片片段候選': 'Arrangement draft based on the video excerpt',
  '來源譜單曲候選': 'Single-piece draft based on the source score',
  '完整來源譜單曲候選': 'Single-piece draft based on the complete source score',
  '六聲部備選 MuseScore': 'Alternate six-part MuseScore score',
  '六聲部 五線譜': 'Six-part staff score',
  '獨奏＋鋼琴': 'Solo with piano',
  '二重奏＋鋼琴': 'Duet with piano',
  '正常版': 'Standard edition',
  '技巧版': 'Technical edition',
  '四段串燒候選 · 18頁 · 原生可編輯': 'Four-section medley draft · 18 pages · Editable MuseScore file',
  '前奏與收束修訂候選，含反覆': 'Draft with a revised introduction and ending, including repeats',
  '單曲候選，完整結尾': 'Single-piece draft with the full ending',
  '來源譜改編單曲候選': 'Single-piece adaptation draft from the source score',
  '獨奏＋鋼琴 staff': 'Solo with piano (staff notation)',
  '獨奏＋鋼琴 numbered-wind-and-staff-piano': 'Solo with piano (mixed notation)',
  '二重奏 staff': 'Duet (staff notation)',
  '二重奏 numbered': 'Duet (Jianpu)',
  '四重奏 staff': 'Quartet (staff notation)',
  '四重奏 numbered': 'Quartet (Jianpu)',
  '作曲資訊見譜面': 'See the score for composer credits',
  '作曲與原編曲資訊見譜面': 'See the score for composer and original arrangement credits',
  '待聽奏驗收': 'Listening review pending',
  '編曲候選・待聽奏驗收': 'Arrangement draft · Listening review pending',
  '既有範例・聽奏另計': 'Existing example · Listening review tracked separately',
  '樂譜權利獨立於網站 MIT；原曲及第三方編曲權利保留，個別授權待補。': 'Score rights are separate from the website’s MIT license. Rights in the original compositions and third-party arrangements are reserved. Individual license details are pending.',
  'HarpScore 製作與重製版本；聽奏與排練驗收另計。': 'Produced and re-engraved with HarpScore. Listening and rehearsal reviews are tracked separately.',
  'HarpScore 編曲候選，尚待聽奏與排練驗收。': 'HarpScore arrangement draft. Listening and rehearsal reviews are pending.',
  '完整展開 152 小節的獨奏加鋼琴、二重奏與四重奏五線譜及簡譜範例。': 'Complete 152-bar examples for solo with piano, duet and quartet in staff notation and Jianpu.',
}));

export function scoreCopy(value: string, locale: Locale) {
  return locale === 'en' ? english.get(value) ?? value : value;
}

export function notationLabel(id: string, locale: Locale) {
  return notation[id as keyof typeof notation]?.[locale === 'en' ? 1 : 0] ?? id;
}

export function sourceLanguage(value: string) {
  if (/[\p{Script=Hiragana}\p{Script=Katakana}]/u.test(value)) return 'ja';
  return /\p{Script=Han}/u.test(value) ? 'zh-Hant' : undefined;
}

export function quantity(locale: Locale, n: number, zh: string, one: string, many = `${one}s`) {
  return locale === 'en' ? `${n} ${n === 1 ? one : many}` : `${n} ${zh}`;
}
