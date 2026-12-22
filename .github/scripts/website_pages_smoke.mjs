import assert from 'node:assert/strict';
import { chromium } from 'playwright';
const origin='http://127.0.0.1:8080/SoulStream';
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
  const page=await browser.newPage({viewport:{width:1366,height:900}});
  page.on('pageerror', e=>console.log('Flutter browser page error:', String(e)));
  page.on('requestfailed', r=>console.log('Browser request failed:', new URL(r.url()).hostname, r.failure()?.errorText));
  // Shared link routing uses the actual Flutter web bundle, not a substitute player.
  await page.goto(origin+'/');
  await page.locator('.secondary-link').click();
  assert.match(page.url(),/\/player\/$/);
  await page.waitForSelector('flutter-view',{timeout:60000});
  assert.match(await page.title(),/SoulStream/);
  const entry=await page.request.get(origin+'/player/main.dart.js');
  assert.equal(entry.status(),200);
  assert.ok((await entry.body()).length>100000);
  await page.screenshot({path:'marketing-flutter-player.png'});
  // No intermediate song screen: the OS may intercept a verified App Link;
  // in a browser without interception the same ID goes straight to Flutter.
  const id='Abcd1234EFg';
  await page.goto(origin+'/song/?v='+id+'&title=%3Cscript%3Eunsafe%3C%2Fscript%3E&artist=Example');
  await page.waitForURL(origin+'/player/?v='+id,{timeout:20000});
  await page.waitForSelector('flutter-view',{timeout:60000});
  const semantics=page.locator('flt-semantics-placeholder').first();
  if(await semantics.count()) await semantics.evaluate(el=>el.click());
  await page.waitForFunction(()=>document.body.innerHTML.includes('YouTube video (Abcd1234EFg)'),undefined,{timeout:20000});
  assert.equal(await page.locator('#title script').count(),0);
  await page.screenshot({path:'marketing-flutter-shared-track.png'});
  // Mobile and desktop-mode Brave-like UAs have identical direct routing.
  for(const userAgent of [
    'Mozilla/5.0 (Linux; Android 14; SM-A325F) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/140.0.0.0 Mobile Safari/537.36 Brave/1.80',
    'Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/140.0.0.0 Safari/537.36 Brave/1.80'
  ]){
    const browserPage=await browser.newPage({viewport:{width:390,height:844},userAgent});
    for(const route of ['song','test-song']){
      await browserPage.goto(origin+'/'+route+'/?v='+id+'&redirect=https://example.invalid');
      await browserPage.waitForURL(origin+'/player/?v='+id,{timeout:20000});
    }
    await browserPage.close();
  }
  for(const route of ['song','test-song']){
    await page.goto(origin+'/'+route+'/?v='+id+'&v='+id);
    assert.match(await page.locator('#message').innerText(),/invalid or incomplete/);
    assert.match(page.url(),new RegExp('/'+route+'/'));
    await page.goto(origin+'/'+route+'/?v=https://example.invalid');
    assert.match(await page.locator('#message').innerText(),/invalid or incomplete/);
  }
  console.log('Actual Flutter browser player and shared-song route passed');
  await page.close();
} finally { await browser.close(); }