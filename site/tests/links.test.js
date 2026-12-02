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
  for (const file of ['SKILL.md', 'llms.txt', 'llms-full.txt', 'downloads/harpscore-musescore-plugin.zip', 'downloads/harpscore-skill.zip', 'downloads/source.zip']) {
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
    assert.deepEqual(getDownloads(zhHTML), getDownloads(enHTML), route);
  }
});

test('both homes expose the starter prompt and direct MuseScore templates', { skip: !existsSync(join(DIST, 'index.html')) }, () => {
  for (const [locale, heading, copy] of [
    ['', '給 AI agent 的 Prompt', '複製 Prompt'],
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
