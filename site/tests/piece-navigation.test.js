// Links from the catalogue to each edition, and what each row says about its review.
// Reads the built site, like links.test.js. Run after `npm run build`.
import test from 'node:test';
import assert from 'node:assert/strict';
import { existsSync, readFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import { join } from 'node:path';

const DIST = fileURLToPath(new URL('../dist/', import.meta.url));
const BASE = '/harpscore/';
const options = { skip: !existsSync(join(DIST, 'pieces/index.html')) };
const read = (...path) => readFileSync(join(DIST, ...path), 'utf8');
const text = (html) => html.replace(/<[^>]*>/g, '').trim();
const rows = (html) => html.split(/<li\b[^>]*\bdata-piece\b/).slice(1);

for (const prefix of ['', 'en/']) {
  test(`${prefix || 'zh'}: every edition link lands on its own card, with a download`, options, () => {
    const links = [...read(prefix, 'pieces/index.html').matchAll(/<a\b[^>]*\bdata-edition\b[^>]*>/g)]
      .map(([tag]) => tag.match(/href="([^"]+)"/)[1]);
    assert.ok(links.length > 0);
    assert.equal(new Set(links).size, links.length);
    for (const link of links) {
      const [path, id] = link.split('#');
      assert.ok(path.startsWith(`${BASE}${prefix}pieces/`), link);
      const card = read(path.slice(BASE.length), 'index.html').split('<article').find((part) => part.includes(`id="${id}"`));
      assert.match(card ?? '', /<a\b[^>]*\bdownload\b/, link);
    }
  });

  test(`${prefix || 'zh'}: edition links show an arrow that screen readers skip`, options, () => {
    const links = [...read(prefix, 'pieces/index.html').matchAll(/<a\b[^>]*\bdata-edition\b[^>]*>(.*?)<\/a>/gs)];
    assert.ok(links.length > 0);
    for (const [, content] of links) assert.match(content, /<span\b[^>]*aria-hidden="true"[^>]*>→<\/span>\s*$/);
  });

  test(`${prefix || 'zh'}: every row explains its status without implying approval`, options, () => {
    const pieces = rows(read(prefix, 'pieces/index.html'));
    assert.ok(pieces.length > 0);
    const notes = new Map();
    for (const piece of pieces) {
      const status = piece.match(/<p class="review-status[^>]*>(.*?)<\/p>/s);
      const note = piece.match(/<p class="review-note[^>]*>(.*?)<\/p>/s);
      assert.ok(status && note, text(piece.slice(piece.indexOf('<h2'), piece.indexOf('</h2>'))));
      assert.match(text(note[1]), prefix ? /^(No |Awaiting )/ : /未|無/);
      notes.set(text(status[1]), text(note[1]));
    }
    assert.equal(new Set(notes.values()).size, notes.size, 'each status has its own explanation');
  });
}
