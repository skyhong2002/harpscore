// Every same-site href/src in the built site must point at a published file.
// Run after `npm run build`; skipped when there is no build output yet.
import test from 'node:test';
import assert from 'node:assert/strict';
import { existsSync, readFileSync, readdirSync, statSync } from 'node:fs';
import { join } from 'node:path';

const DIST = new URL('../dist/', import.meta.url).pathname;
const BASE = '/harpscore/';

function pages(dir) {
  return readdirSync(dir).flatMap((name) => {
    const path = join(dir, name);
    if (statSync(path).isDirectory()) return pages(path);
    return name.endsWith('.html') ? [path] : [];
  });
}

test('internal links resolve in the built site', { skip: !existsSync(join(DIST, 'index.html')) }, () => {
  const broken = new Set();
  for (const page of pages(DIST)) {
    for (const [, ref] of readFileSync(page, 'utf8').matchAll(/(?:href|src)="([^"#?]+)/g)) {
      if (!ref.startsWith(BASE)) continue;
      const path = join(DIST, decodeURIComponent(ref.slice(BASE.length)));
      if (!existsSync(path) || (statSync(path).isDirectory() && !existsSync(join(path, 'index.html')))) {
        broken.add(`${page.slice(DIST.length)} -> ${ref}`);
      }
    }
  }
  assert.deepEqual([...broken], []);
});

test('downloads and agent files are published', { skip: !existsSync(join(DIST, 'index.html')) }, () => {
  for (const file of ['SKILL.md', 'llms.txt', 'llms-full.txt', 'llms-en.txt', 'llms-full-en.txt', 'downloads/agent-kit.zip', 'downloads/harpscore-musescore-plugin.zip', 'downloads/harpscore-skill.zip', 'downloads/source.zip']) {
    assert.ok(existsSync(join(DIST, file)), file);
  }
});

test('every public page has working locale alternates and shared downloads', { skip: !existsSync(join(DIST, 'index.html')) }, () => {
  const origin = 'https://skyhong2002.github.io';
  const zh = pages(DIST).map((path) => path.slice(DIST.length))
    .filter((path) => path.endsWith('index.html') && !path.startsWith('en/'));
  const getDownloads = (html) => [...html.matchAll(/<a [^>]*href="([^"]+)"[^>]*\bdownload(?: |>)/g)].map((match) => match[1]);
  for (const file of zh) {
    const route = file.slice(0, -'index.html'.length);
    const zhHTML = readFileSync(join(DIST, file), 'utf8');
    const enHTML = readFileSync(join(DIST, 'en', file), 'utf8');
    for (const [html, lang, local, alternate] of [
      [zhHTML, 'zh-Hant', BASE + route, BASE + 'en/' + route],
      [enHTML, 'en', BASE + 'en/' + route, BASE + route],
    ]) {
      assert.ok(html.includes(`<html lang="${lang}">`), local);
      assert.ok(html.includes(`rel="canonical" href="${origin}${local}"`), local);
      assert.ok(html.includes(`hreflang="${lang === 'en' ? 'zh-Hant' : 'en'}" href="${origin}${alternate}"`), local);
      assert.ok(html.includes(`class="language-switch" href="${alternate}"`), local);
    }
    const zhDownloads = getDownloads(zhHTML);
    const enDownloads = getDownloads(enHTML);
    if (route === 'brief/') {
      assert.ok(zhDownloads.includes(`${BASE}examples/brief.json`));
      assert.ok(enDownloads.includes(`${BASE}examples/brief.en.json`));
      assert.deepEqual(zhDownloads.map(ref => ref.replace(/\/examples\/brief\.json$/, '/examples/brief.en.json')), enDownloads);
    } else {
      assert.deepEqual(zhDownloads, enDownloads, route);
    }
  }
});

test('both homes expose the starter prompt and direct MuseScore templates', { skip: !existsSync(join(DIST, 'index.html')) }, () => {
  for (const [locale, heading, copy] of [
    ['', '給 AI 的指令', '複製指令'],
    ['en/', 'Prompt for your AI agent', 'Copy prompt'],
  ]) {
    const html = readFileSync(join(DIST, locale, 'index.html'), 'utf8');
    assert.ok(html.includes('href="#agent"'));
    assert.ok(html.includes(heading));
    assert.ok(html.includes(copy));
    assert.ok(html.includes('$harpscore'));
    assert.ok(html.includes(`href="${BASE}${locale}brief/"`));
    for (const id of ['duet', 'quartet', 'quintet']) {
      assert.ok(html.includes(`href="${BASE}downloads/templates/harpscore-${id}.mscz" download`));
    }
  }
});

test('each English chapter preserves the original heading structure and rule anchors', { skip: !existsSync(join(DIST, 'index.html')) }, () => {
  const docsDir = new URL('../../docs/', import.meta.url).pathname;
  const englishDir = new URL('../../docs-en/', import.meta.url).pathname;
  const chapters = (dir) => readdirSync(dir, { recursive: true }).filter(name => name.endsWith('.md')).sort();
  const headings = (markdown) => [...markdown.matchAll(/^(#{1,6}) /gm)].map(match => match[1]);
  const ids = (markdown) => [...markdown.matchAll(/^(?:- )?([A-Z]\d{2,3}[a-z]?) · /gm)].map(match => match[1]);
  const originals = chapters(docsDir);
  assert.deepEqual(chapters(englishDir), originals);
  for (const name of originals) {
    const zh = readFileSync(join(docsDir, name), 'utf8');
    const en = readFileSync(join(englishDir, name), 'utf8');
    assert.deepEqual(headings(en), headings(zh), name);
    assert.deepEqual(ids(en), ids(zh), name);
    const path = join('docs', name.slice(0, -3), 'index.html');
    for (const [relative, lang] of [[path, 'zh-Hant'], [join('en', path), 'en']]) {
      const html = readFileSync(join(DIST, relative), 'utf8');
      assert.ok(html.includes(`class="prose" lang="${lang}"`), relative);
      for (const id of ids(zh)) assert.ok(html.includes(`id="${id}"`), `${relative}#${id}`);
    }
  }
});

test('both headers use the site mark and English rule search indexes translated words', { skip: !existsSync(join(DIST, 'index.html')) }, () => {
  for (const prefix of ['', 'en']) {
    const html = readFileSync(join(DIST, prefix, 'index.html'), 'utf8');
    assert.match(html, /class="wordmark"[^>]*>\s*<img src="\/harpscore\/favicon\.svg"/);
  }
  const rules = readFileSync(join(DIST, 'en/rules/index.html'), 'utf8');
  assert.match(rules, /data-search="j08b[^"]*octave dots/);
  assert.match(rules, /href="\/harpscore\/en\/docs\/rules\/source-verification\/#S01"/);
  assert.match(rules, /href="\/harpscore\/en\/docs\/engraving\/readable-staff-notation\/#N01"/);
  const jianpu = readFileSync(join(DIST, 'en/docs/rules/jianpu/index.html'), 'utf8');
  assert.match(jianpu, /href="\/harpscore\/en\/docs\/engraving\/jianpu-plugin\/"/);
  assert.match(jianpu, /href="\/harpscore\/en\/docs\/rules\/verification\/#V21a"/);
  const guide = readFileSync(join(DIST, 'en/docs/engraving/jianpu-plugin/index.html'), 'utf8');
  assert.match(guide, /id="page-by-page-verification"/);
});

test('downloads and homepage prompts point readers to their language', { skip: !existsSync(join(DIST, 'index.html')) }, () => {
  for (const [prefix, docs, suffix] of [['', 'docs/', ''], ['en/', 'docs-en/', '-en']]) {
    const home = readFileSync(join(DIST, prefix, 'index.html'), 'utf8');
    const downloads = readFileSync(join(DIST, prefix, 'download/index.html'), 'utf8');
    assert.ok(home.includes(`href="${BASE}llms${suffix}.txt"`));
    for (const page of [home, downloads]) {
      const prompt = page.replace(/<wbr\b[^>]*>/g, '').match(/<pre\b[^>]*>([^<]+)<\/pre>/)?.[1];
      assert.ok(prompt?.includes(docs));
      assert.ok(prompt.includes('https://github.com/skyhong2002/harpscore'));
    }
    assert.ok(downloads.includes(`href="${BASE}llms-full${suffix}.txt"`));
  }
});
