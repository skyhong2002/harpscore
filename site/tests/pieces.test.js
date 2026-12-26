import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync, existsSync } from 'node:fs';
import { createHash } from 'node:crypto';
const catalog = JSON.parse(readFileSync(new URL('../src/data/arrangements.json', import.meta.url), 'utf8'));

test('published pieces have HarpScore production evidence and unique edition previews', () => {
  const all = catalog.pieces.flatMap(piece => piece.editions);
  assert.equal(new Set(all.map(e => e.sha256)).size, all.length);
  assert.equal(new Set(all.map(e => e.image)).size, all.length);
  for (const piece of catalog.pieces) {
    assert.equal(piece.production, 'HarpScore');
    assert.ok(piece.editions.length > 0);
    for (const edition of piece.editions) {
      assert.match(edition.production_record_sha256, /^[a-f0-9]{64}$/);
      assert.match(edition.sha256, /^[a-f0-9]{64}$/);
      assert.ok(edition.filename.endsWith('.mscz'));
      const download = new URL(edition.file);
      assert.equal(download.origin, 'https://github.com');
      const release = edition.engraving ? `scores-layout-${catalog.updated}` : 'scores-2026-10-31';
      assert.equal(download.pathname, `/skyhong2002/harpscore/releases/download/${release}/${encodeURIComponent(edition.filename)}`);
      assert.equal(edition.image, `/images/arrangements/${edition.id}.webp`);
      assert.match(edition.preview_sha256, /^[a-f0-9]{64}$/);
      const image = new URL(`../public${edition.image}`, import.meta.url);
      assert.ok(existsSync(image), `${piece.title}: ${edition.label}`);
      if (edition.engraving) {
        assert.equal(createHash('sha256').update(readFileSync(image)).digest('hex'), edition.preview_sha256);
        const report = JSON.parse(readFileSync(new URL(`../public${edition.engraving.report}`, import.meta.url), 'utf8'));
        assert.equal(report.score_sha256, edition.sha256);
        assert.equal(report.preview_sha256, edition.preview_sha256);
        assert.equal(report.pages.length, edition.engraving.pages);
        assert.ok(report.pages.every((page, index) => page.page === index + 1));
      }
      assert.doesNotMatch(edition.label, /Source_Imported/);
    }
  }
});

test('public catalog does not disclose local provenance paths or include raw imports', () => {
  assert.doesNotMatch(JSON.stringify(catalog), /\/Users\/|\/home\/|file:\/\/|Source_Imported|Library_Catalog/);
  assert.ok(catalog.pieces.every(p => p.license.includes('MIT')));
});

test('notation comparison publishes both renders of each passage', () => {
  const assets = JSON.parse(readFileSync(new URL('../src/data/jianpu-demo.json', import.meta.url), 'utf8'));
  for (const passage of ['9-12', '33-36']) {
    for (const notation of ['staff', 'numbered', 'paired']) {
      const name = `entertainer-${notation}-${passage}.webp`;
      const file = readFileSync(new URL(`../public/images/jianpu/${name}`, import.meta.url));
      assert.equal(createHash('sha256').update(file).digest('hex'), assets[name].sha256);
    }
  }
});
