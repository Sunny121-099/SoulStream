import { chromium } from 'playwright';
import assert from 'node:assert/strict';
import { mkdir } from 'node:fs/promises';

const browser = await chromium.launch({ headless: true });
const page = await browser.newPage({ viewport: { width: 1366, height: 900 } });
const errors = [];
page.on('pageerror', error => errors.push(String(error)));
await mkdir('build/web-smoke', { recursive: true });
await page.addInitScript(() => {
  // Observe actual media elements, including elements not attached to DOM.
  window.__observedMedia = [];
  const original = HTMLMediaElement.prototype.play;
  HTMLMediaElement.prototype.play = function (...args) {
    if (!window.__observedMedia.includes(this)) window.__observedMedia.push(this);
    return original.apply(this, args);
  };
});
async function semantic(label) {
  const exact = page.getByLabel(label, { exact: true }).first();
  const labelled = page.locator('[aria-label]').filter({ hasText: label }).first();
  const role = page.getByRole('button', { name: label, exact: true }).first();
  for (const locator of [exact, role, page.getByText(label, { exact: true }).first(), labelled]) {
    if (await locator.isVisible().catch(() => false)) return locator;
  }
  throw Error('Missing UI control: ' + label);
}
async function click(label, fallback) { 
  if (fallback) {
    try { const loc = await semantic(label); await loc.click({ timeout: 1500 }); return; } catch (_) {}
    await page.mouse.click(...fallback); 
    await page.waitForTimeout(500);
    return;
  }
  for (let i = 0; i < 40; i++) {
    try { await (await semantic(label)).click({ timeout: 1500 }); return; }
    catch (_) { await page.waitForTimeout(400); }
  }
  throw Error('Unable to activate ' + label);
}
try {
  await page.goto('http://127.0.0.1:8766/SoulStream/player/', { waitUntil: 'domcontentloaded' });
  await page.waitForSelector('flutter-view', { timeout: 60000 });
  const semantics = page.locator('flt-semantics-placeholder').first();
  if (await semantics.count()) {
    await semantics.evaluate(el => el.click());
    if (await semantics.count()) {
      await semantics.focus();
      await page.keyboard.press('Enter');
    }
  }
  await page.waitForTimeout(2500);
  await page.screenshot({ path: 'build/web-smoke/home.png' });
  await click('Search songs or artists', [1135, 25]);
  await page.waitForTimeout(500);
  await page.screenshot({ path: 'build/web-smoke/search.png' });
  await page.keyboard.type('Example music query');
  await page.keyboard.press('Enter');
  await page.waitForTimeout(800);
  assert((await page.locator('body').innerHTML()).includes('Connect a restricted YouTube Data API key'),
      'Catalog limitation must be visible without key');
  await page.screenshot({ path: 'build/web-smoke/catalog-limitation.png' });
  // Navigate back to home via Escape/Back or dock.
  await click('Back', [222, 28]);
  await click('Library', [869, 860]);
  await page.screenshot({ path: 'build/web-smoke/library.png' });
  await click('Local Music', [420, 380]);
  await page.waitForTimeout(400);
  await page.screenshot({ path: 'build/web-smoke/local-music.png' });
  const chooser = page.waitForEvent('filechooser', { timeout: 15000 });
  await click('Choose audio files', [685, 525]);
  await (await chooser).setFiles('assets/audio/sunny_horizon.wav');
  await click('sunny_horizon.wav', [450, 96]);
  await page.waitForFunction(() => window.__observedMedia.some(m =>
    m.currentSrc.startsWith('blob:') && m.currentTime > .3 && !m.paused),
    undefined, { timeout: 25000 });
  await page.screenshot({ path: 'build/web-smoke/local-playback.png' });
  // The actual audio element advanced, not only a fake progress label.
  const reading = await page.evaluate(() => window.__observedMedia.map(m =>
    ({ currentTime: m.currentTime, paused: m.paused, local: m.currentSrc.startsWith('blob:') })));
  console.log('Browser playback observed:', JSON.stringify(reading));
  assert(reading.some(m => m.local && m.currentTime > .3));
  assert.deepEqual(errors, [], 'Uncaught browser exceptions');
} finally {
  await page.screenshot({ path: 'build/web-smoke/final.png' }).catch(() => {});
  console.log('Semantics:', await page.locator('[aria-label]').evaluateAll(es => es.map(e => e.getAttribute('aria-label'))).catch(() => []));
  await browser.close();
}
