import assert from 'node:assert/strict';
import { chromium } from 'playwright';
const origin='http://127.0.0.1:8080';
const browser=await chromium.launch({headless:true});
try {
  for (const [width,height] of [[1440,900],[390,844],[320,720]]) {
    const page=await browser.newPage({viewport:{width,height},reducedMotion:'reduce'});
    const errors=[];
    page.on('pageerror',e=>errors.push(String(e)));
    await page.goto(origin+'/',{waitUntil:'load'});
    assert.match(await page.title(),/SoulStream/);
    assert.equal(await page.locator('h1').count(),1);
    assert.equal(await page.evaluate(()=>document.documentElement.scrollWidth<=innerWidth),true,'horizontal overflow');
    const hero=page.locator('.hero-download');
    const sticky=page.locator('.download-link.small');
    assert.ok(await hero.isVisible());
    const initial=await hero.boundingBox();
    assert.ok(initial.y>=0 && initial.y+initial.height<=height,'hero APK link must be above fold');
    assert.ok(await sticky.isVisible());
    assert.match(await sticky.getAttribute('href'),/releases\/download\/v1\.0\.302\/app-release\.apk$/);
    assert.match(await sticky.innerText(),/Android/);
    assert.ok(parseFloat(await page.locator('.phone').evaluate(e=>getComputedStyle(e).animationDuration))<=.01,'reduced-motion');
    if(width===1440)await page.screenshot({path:'marketing-desktop.png',fullPage:true,animations:'disabled'});
    if(width===390)await page.screenshot({path:'marketing-mobile.png',fullPage:true,animations:'disabled'});
    if(width===320)await page.screenshot({path:'marketing-small-mobile.png',animations:'disabled'});
    await page.locator('button[data-scene="rain"]').click();
    assert.match(await page.locator('#landscape').getAttribute('class'),/\brain\b/);
    assert.equal(await page.locator('button[data-scene="rain"]').getAttribute('aria-pressed'),'true');
    await page.locator('button[data-scene="night"]').click();
    assert.equal(await page.locator('#scene-label').innerText(),'Late Night');
    await page.locator('#faq summary').first().click();
    assert.equal(await page.locator('#faq details').first().evaluate(e=>e.open),true);
    const bounds=await sticky.boundingBox();assert.ok(bounds.y>=0&&bounds.y+bounds.height<=height,'sticky APK visible after scroll');
    assert.deepEqual(errors,[]);
    console.log(width+'px layout + controls + Android CTAs passed');
    await page.close();
  }
  const page=await browser.newPage({viewport:{width:390,height:844},userAgent:'Mozilla/5.0 (Linux; Android 12) Chrome/130.0 Mobile'});
  // Deterministic routing integration, not a substitute for the independent
  // real Audius search/playback checks. Avoid external media requests.
  await page.route('https://**/*',route=>route.fulfill({
    status:200,contentType:'application/json',body:'{"data":[]}'
  }));
  await page.goto(origin+'/');
  await page.locator('.secondary-link').click();
  assert.match(page.url(),/\/player\/$/);
  assert.match(await page.locator('h1').innerText(),/Find something/);
  await page.goto(origin+'/song/?v=Abcd1234EFg&title=%3Cscript%3Eunsafe%3C%2Fscript%3E&artist=Example');
  assert.equal(await page.locator('#title').innerText(),'<script>unsafe</script>');
  assert.equal(await page.locator('#title script').count(),0);
  assert.match(await page.locator('#open').getAttribute('href'),/^intent:\/\/song\/\?v=Abcd1234EFg/);
  assert.equal(await page.locator('#web-player').getAttribute('href'),'../player/?v=Abcd1234EFg');
  await page.locator('#web-player').click();
  assert.match(page.url(),/\/player\/\?v=Abcd1234EFg$/);
  assert.equal(await page.locator('#videoUrl').inputValue(),'https://www.youtube.com/watch?v=Abcd1234EFg');
  assert.equal(await page.locator('iframe.yt-frame').getAttribute('src'),'https://www.youtube.com/embed/Abcd1234EFg');
  await page.goto(origin+'/song/?v=Abcd1234EFg&v=Abcd1234EFg');
  assert.match(await page.locator('#message').innerText(),/invalid or incomplete/);
  assert.equal(await page.locator('#web-player').isVisible(),false);
  console.log('Browser player and shared-song routes passed (mock provider responses)');
  await page.close();
} finally { await browser.close(); }