import type { Locale } from './i18n';

const notation = {
  staff: ['五線總譜', 'Full score in staff notation'],
  numbered: ['簡譜總譜', 'Full score in Jianpu'],
  'numbered-wind-and-staff-piano': ['口琴簡譜＋鋼琴五線譜', 'Harmonica in Jianpu + piano in staff notation'],
} satisfies Record<string, [string, string]>;

/** Short names, shared by the filter, the card tags and the edition shortcuts. */
const tags = {
  numbered: ['簡譜', 'Jianpu'],
  staff: ['五線譜', 'Staff notation'],
  'numbered-wind-and-staff-piano': ['口琴簡譜＋鋼琴五線譜', 'Jianpu + piano staff'],
} satisfies Record<keyof typeof notation, [string, string]>;

export const NOTATIONS = Object.keys(tags);

const english = new Map(Object.entries({
  '簡譜總譜': 'Jianpu score',
  '五線譜總譜': 'Staff score',
  '總譜': 'Full score',
  '六聲部': 'Six parts',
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
  // The label's page count is out of date. Pages come from the engraving report.
  '四段串燒候選 · 18頁 · 原生可編輯': 'Four-section medley draft',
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
  '既有範例・聽奏另計': 'Sample score · No listening review on record',
  '樂譜權利獨立於網站 MIT；原曲及第三方編曲權利保留，個別授權待補。': 'Score rights are separate from the website’s MIT license. Rights in the original compositions and third-party arrangements are reserved. Individual license details are pending.',
  'HarpScore 製作與重製版本；聽奏與排練驗收另計。': 'Produced or re-engraved with HarpScore. Inclusion here does not mean a score has passed a listening or rehearsal review.',
  'HarpScore 編曲候選，尚待聽奏與排練驗收。': 'HarpScore arrangement draft. Listening and rehearsal reviews are pending.',
  '完整展開 152 小節的獨奏加鋼琴、二重奏與四重奏五線譜及簡譜範例。': 'Complete 152-bar examples for solo with piano, duet and quartet in staff notation and Jianpu.',
}));

// Piece records written in English, and catalogue shorthand spelled out for readers.
const chinese = new Map(Object.entries({
  '待聽奏驗收': '尚未完成聽奏驗收',
  '編曲候選・待聽奏驗收': '編曲候選版，尚未完成聽奏驗收',
  '既有範例・聽奏另計': '範例譜，尚無聽奏驗收紀錄',
  'HarpScore 製作與重製版本；聽奏與排練驗收另計。': '由 HarpScore 製作或重製。收錄不代表已通過聽奏或排練驗收。',
  'HarpScore 編曲候選，尚待聽奏與排練驗收。': 'HarpScore 編曲候選版，尚未完成聽奏與排練驗收。',
  '影片曲式候選': '依影片曲式編配的候選版',
  '影片片段候選': '依影片片段編配的候選版',
  '來源譜單曲候選': '依來源譜編配的單曲候選版',
  '完整來源譜單曲候選': '依完整來源譜編配的單曲候選版',
  '來源譜改編單曲候選': '由來源譜改編的單曲候選版',
  '四段串燒候選 · 18頁 · 原生可編輯': '四段串燒候選版',
  '前奏與收束修訂候選，含反覆': '修訂前奏與結尾的候選版，含反覆',
  '單曲候選，完整結尾': '單曲候選版，含完整結尾',
  '六聲部備選 MuseScore': '六聲部備選版',
  'half note = 72': '二分音符 = 72',
  'Public Domain composition; MIT adaptation': '原曲屬公有領域；改編採 MIT 授權',
  'Mutopia 1902 edition': 'Mutopia 1902 年版',
}));

/** Catalogue shorthand for a draft, without the word "draft": the status beside it already says so. */
const draftNotes = new Map(Object.entries({
  '影片曲式候選': ['依影片曲式編配', 'Based on the video form'],
  '影片片段候選': ['依影片片段編配', 'Based on the video excerpt'],
  '來源譜單曲候選': ['依來源譜編配的單曲', 'Single piece from the source score'],
  '完整來源譜單曲候選': ['依完整來源譜編配的單曲', 'Single piece from the complete source score'],
  '來源譜改編單曲候選': ['由來源譜改編的單曲', 'Single piece adapted from the source score'],
  '四段串燒候選 · 18頁 · 原生可編輯': ['四段串燒', 'Four-section medley'],
  '前奏與收束修訂候選，含反覆': ['修訂前奏與結尾，含反覆', 'Revised introduction and ending, with repeats'],
  '單曲候選，完整結尾': ['單曲，含完整結尾', 'Single piece with the full ending'],
}));

/** An edition's own label and status, naming a draft only once. */
export function editionNotes({ label, status }: { label: string; status?: string }, locale: Locale) {
  const short = status === '編曲候選・待聽奏驗收' ? draftNotes.get(label) : undefined;
  const index = locale === 'en' ? 1 : 0;
  return {
    name: short?.[index] ?? scoreCopy(label, locale),
    status: status && (short ? ['候選版，尚未完成聽奏驗收', 'Draft, listening review pending'][index] : scoreCopy(status, locale)),
  };
}

export function scoreCopy(value: string, locale: Locale) {
  return (locale === 'en' ? english : chinese).get(value) ?? value;
}

/** The amber bar marks drafts, on the catalogue and on each piece. */
export function isDraft(status: string) {
  return status.startsWith('編曲候選');
}

/** Whether an edition's status says its listening review is still to come. */
export function reviewPending(status: string) {
  return status.includes('待聽奏驗收');
}

const reviewTags = new Map(Object.entries({
  '待聽奏驗收': ['待聽奏', 'Review pending'],
  '編曲候選・待聽奏驗收': ['候選版', 'Draft'],
  '既有範例・聽奏另計': ['範例', 'Sample'],
}));
/** Statuses the catalogue shortens, in the order its key explains them. */
export const REVIEW_STATUSES = [...reviewTags.keys()];

/** One or two words for a list. The page has to define them: scoreCopy() gives the full status. */
export function reviewTag(status: string, locale: Locale) {
  return reviewTags.get(status)?.[locale === 'en' ? 1 : 0] ?? scoreCopy(status, locale);
}

export function notationLabel(id: string, locale: Locale) {
  return notation[id as keyof typeof notation]?.[locale === 'en' ? 1 : 0] ?? id;
}

export function notationTag(id: string, locale: Locale) {
  return tags[id as keyof typeof tags]?.[locale === 'en' ? 1 : 0] ?? id;
}

/** What an edition is for, without its notation: "五線譜總譜" for a quintet is "五重奏". */
export function editionEnsemble({ label, ensemble }: { label: string; ensemble: string }) {
  const name = label.replace(/\s*(?:簡譜|五線譜)\s*/, '');
  if (name !== '總譜') return name || label;
  return { solo: '獨奏', duet: '二重奏', quartet: '四重奏', quintet: '五重奏' }[ensemble] ?? name;
}

/**
 * Editions of the same ensemble, in the order of the notation filter. Pairs come first, so a
 * two-column layout keeps both notations of an ensemble on one line.
 */
export function editionGroups<E extends { label: string; ensemble: string; notation: string }>(editions: E[]) {
  const groups = new Map<string, E[]>();
  for (const edition of editions) {
    const name = editionEnsemble(edition);
    groups.set(name, [...(groups.get(name) ?? []), edition]);
  }
  const order = ({ notation }: E) => NOTATIONS.indexOf(notation);
  return [...groups]
    .map(([name, group]) => ({ name, editions: group.sort((a, b) => order(a) - order(b)) }))
    .sort((a, b) => a.editions.length % 2 - b.editions.length % 2);
}

const ensembleTags = {
  solo: ['獨奏', 'Solo'],
  'solo-piano': ['獨奏＋鋼琴', 'Solo + piano'],
  duet: ['二重奏', 'Duet'],
  'duet-piano': ['二重奏＋鋼琴', 'Duet + piano'],
  quartet: ['四重奏', 'Quartet'],
  quintet: ['五重奏', 'Quintet'],
  other: ['其他或未標明', 'Other or not specified'],
} satisfies Record<string, [string, string]>;

export type EnsembleKind = keyof typeof ensembleTags;
export const ENSEMBLE_KINDS = Object.keys(ensembleTags) as EnsembleKind[];

/**
 * The ensemble an edition can be filtered by. The catalogue's ensemble field follows the number of
 * staves, so a duet with piano is filed there as "quartet". An ensemble named in the label wins, and
 * the field counts only when the label names none. Nothing is inferred from staves or file names.
 */
export function ensembleKind({ label, ensemble }: { label: string; ensemble: string }): EnsembleKind {
  const named = label.match(/^(獨奏|二重奏|四重奏|五重奏)(＋鋼琴)?(?=\s|$)/)?.[0];
  const kind = ENSEMBLE_KINDS.find((id) => named ? ensembleTags[id][0] === named : id === ensemble);
  return kind ?? 'other';
}

export function ensembleTag(id: EnsembleKind, locale: Locale) {
  return ensembleTags[id][locale === 'en' ? 1 : 0];
}

/**
 * How a list names each of a piece's edition groups. "detail" tells apart groups the ensemble alone
 * does not. "note" is the edition's own label where the ensemble is enough.
 */
export function groupLabels(groups: ReturnType<typeof editionGroups<{ label: string; ensemble: string; notation: string; staves?: number }>>, locale: Locale) {
  const kinds = groups.map(({ editions }) => ensembleKind(editions[0]));
  return groups.map(({ name, editions: [edition] }, i): { name: string; detail?: string; note?: string } => {
    const kind = kinds[i];
    if (kind === 'other') {
      if (name !== '總譜') return { name: scoreCopy(name, locale) };
      return {
        name: locale === 'en' ? 'Ensemble not specified' : '編制未標明',
        detail: edition.staves ? quantity(locale, edition.staves, '個譜表', 'staff', 'staves') : undefined,
      };
    }
    const own = name === ensembleTags[kind][0] ? undefined : editionNotes(edition, locale).name;
    const shared = kinds.filter((id) => id === kind).length > 1;
    return { name: ensembleTag(kind, locale), [shared ? 'detail' : 'note']: own };
  });
}

/** Edition label plus its notation, unless the label already says it. */
export function editionName({ label, notation }: { label: string; notation: string }, locale: Locale) {
  const name = scoreCopy(label, locale);
  return /簡譜|五線譜/.test(label) ? name : `${name} · ${notationTag(notation, locale)}`;
}

export function sourceLanguage(value: string) {
  if (/[\p{Script=Hiragana}\p{Script=Katakana}]/u.test(value)) return 'ja';
  return /\p{Script=Han}/u.test(value) ? 'zh-Hant' : undefined;
}

export function quantity(locale: Locale, n: number, zh: string, one: string, many = `${one}s`) {
  return locale === 'en' ? `${n} ${n === 1 ? one : many}` : `${n} ${zh}`;
}

/** Split around quantities such as "152 小節". Odd entries are the quantities, to be kept on one line. */
export function splitQuantities(text: string) {
  return text.split(/(\d+[ -]?(?:小節|個版本|個|首曲目|頁|bars?\b|editions?\b|pieces?\b|pages?\b))/);
}
