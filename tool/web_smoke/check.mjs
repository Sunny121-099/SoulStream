import { chromium } from 'playwright';
import assert from 'node:assert/strict';
import { mkdir } from 'node:fs/promises';

const browser = await chromium.launch({ headless: true });
const page = await browser.newPage({ viewport: { width: 1366, height: 900 } });
const errors = [];
const failures = [];
page.on('pageerror', error => { errors.push(String(error)); console.log('Browser page error:', String(error)); });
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
  await page.waitForTimeout(1000);
  await page.screenshot({ path: 'build/web-smoke/search.png' });
  await page.mouse.click(420,84);
  await page.keyboard.press('Control+A');
  await page.keyboard.type('Example music query');
  await page.keyboard.press('Enter');
  await page.waitForFunction(() => document.body.innerHTML.includes('Connect a restricted YouTube Data API key'),
      undefined, {timeout:15000});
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
  await chooser;
  const input = page.locator('input[type=file]').first();
  await input.setInputFiles('assets/audio/sunny_horizon.wav');
  try {
    await page.waitForFunction(() => !document.querySelector('input[type=file]'), undefined, {timeout:8000});
  } catch (_) {
    // Chromium's file chooser may return before a change event is delivered.
    // Reselect the same fixture via the real file input; do not simulate audio.
    await input.setInputFiles([]);
    await input.setInputFiles('assets/audio/sunny_horizon.wav');
    await page.waitForFunction(() => !document.querySelector('input[type=file]'), undefined, {timeout:8000});
  }
  await page.waitForTimeout(1500);
  await page.screenshot({path:'build/web-smoke/local-file-selected.png'});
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
  await page.mouse.click(245, 785);
  await page.waitForTimeout(1000);
  await page.screenshot({ path: 'build/web-smoke/full-player.png' });
  } catch(error) { failures.push(error); console.log('Local flow failure:', String(error)); }
  try {

  // New browser context: a keyless shared track URL selects the same ID in
  // the existing Flutter Search flow. Nothing plays until the user taps.
  const share = await browser.newPage({ viewport: { width: 1366, height: 900 } });
  await share.goto('http://127.0.0.1:8766/SoulStream/player/?v=M7lc1UVf-VE',
      { waitUntil: 'domcontentloaded' });
  await share.waitForSelector('flutter-view', { timeout: 60000 });
  await share.locator('flt-semantics-placeholder').first().evaluate(el => el.click()).catch(() => {});
  await share.waitForFunction(() => document.body.innerHTML.includes('YouTube video (M7lc1UVf-VE)'), undefined, { timeout: 20000 });
  await share.screenshot({ path: 'build/web-smoke/shared-track.png' });
  await share.mouse.click(500, 221);
  // Verify the real public iframe route; a provider refusing to embed is
  // explicitly reported instead of bypassing restrictions.
  await share.waitForTimeout(5000);
  await share.screenshot({ path: 'build/web-smoke/official-embed.png' });
  const frameUrls = share.frames().map(frame => frame.url());
  console.log('Official iframe routes:', JSON.stringify(frameUrls));
  const frame = share.frames().find(frame => {
    try {
      const url = new URL(frame.url());
      return ['www.youtube.com','www.youtube-nocookie.com','youtube.com'].includes(url.hostname) && url.pathname.startsWith('/embed/');
    } catch (_) { return false; }
  });
  assert(frame, 'The actual official YouTube iframe must mount for the selected video');
  const button = frame.getByRole('button', { name: 'Play', exact: true }).first();
  let playback = 'not confirmed (provider/network may block embed)';
  {
    if (await button.isVisible().catch(() => false)) {
      await button.click({ timeout: 3000 }).catch(() => {});
    } else {
      // Screenshot and official iframe both confirmed this visible Play button.
      await share.mouse.click(683,349);
    }
    await share.waitForTimeout(8000);
    await share.screenshot({ path: 'build/web-smoke/official-embed-after-play.png' });
    const video = frame.locator('video').first();
    if (await video.count()) {
      const state = await video.evaluate(v => ({ currentTime: v.currentTime, paused: v.paused })).catch(() => null);
      if (state && state.currentTime > 0 && !state.paused) playback = 'confirmed: ' + JSON.stringify(state);
    }
  }
  console.log('Official embed playback:', playback);
  await share.close();
  } catch(error) { failures.push(error); console.log('Shared route failure:', String(error)); }
  try {

  // Exercise the real documented Data API adapter with an intercepted test
  // response. This test key is never transmitted to Google.
  const mock = await browser.newPage({ viewport: { width: 1366, height: 900 } });
  await mock.addInitScript(() => localStorage.setItem('flutter.youtube_data_api_key', JSON.stringify('MOCK_LOCAL_TEST_ONLY')));
  let officialRequests = 0;
  const officialQueries = [];
  await mock.route('https://www.googleapis.com/youtube/v3/search**', async route => {
    const url = new URL(route.request().url());
    assert.equal(url.searchParams.get('key'), 'MOCK_LOCAL_TEST_ONLY');
    assert.equal(url.searchParams.get('videoCategoryId'), '10');
    assert.equal(url.searchParams.get('videoEmbeddable'), 'true');
    assert.equal(url.searchParams.get('videoSyndicated'), 'true');
    assert.equal(url.searchParams.get('type'), 'video');
    officialRequests++;
    officialQueries.push(url.searchParams.get('q'));
    await route.fulfill({ contentType: 'application/json', headers: { 'Access-Control-Allow-Origin': '*' },
      body: JSON.stringify({ items: [{ id: { videoId: 'M7lc1UVf-VE' },
          snippet: { title: 'Mock verified catalog track', channelTitle: 'Test channel',
            thumbnails: {} } }] }) });
  });
  await mock.goto('http://127.0.0.1:8766/SoulStream/player/', { waitUntil: 'domcontentloaded' });
  await mock.waitForSelector('flutter-view',{timeout:60000});
  await mock.locator('flt-semantics-placeholder').first().evaluate(el => el.click()).catch(() => {});
  await mock.waitForTimeout(3000);
  await mock.screenshot({ path: 'build/web-smoke/mock-home.png' });
  console.log('Mock browser key seeded:', await mock.evaluate(() => localStorage.getItem('flutter.youtube_data_api_key') !== null));
  console.log('Mock initial official requests:', officialRequests);
  await mock.mouse.click(1135,25);
  await mock.waitForTimeout(1000);
  await mock.mouse.click(420,84);
  await mock.keyboard.press('Control+A');
  await mock.keyboard.type('Mock verified search');
  await mock.keyboard.press('Enter');
  try {
    await mock.waitForFunction(() => document.body.innerHTML.includes('Mock verified catalog track'), undefined, {timeout:20000});
  } finally {
    console.log('Mock observed calls:', officialRequests, officialQueries);
    console.log('Mock semantics:', await mock.locator('[aria-label]').evaluateAll(es => es.map(e => e.getAttribute('aria-label'))));
    await mock.screenshot({ path: 'build/web-smoke/mock-search-observed.png' });
  }
  assert(officialQueries.includes('Mock verified search'), 'Explicit search used the documented YouTube endpoint');
  console.log('Mock official Data API requests:', officialRequests);
  await mock.screenshot({ path: 'build/web-smoke/mock-official-search.png' });
  await mock.close();
  } catch(error) { failures.push(error); console.log('Mock flow failure:', String(error)); }
  assert.deepEqual(failures.map(String), [], 'All browser flows passed');
} finally {
  await page.screenshot({ path: 'build/web-smoke/final.png' }).catch(() => {});
  console.log('Semantics:', await page.locator('[aria-label]').evaluateAll(es => es.map(e => e.getAttribute('aria-label'))).catch(() => []));
  await browser.close();
}
