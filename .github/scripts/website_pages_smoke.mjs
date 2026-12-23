import assert from 'node:assert/strict';
import { chromium } from 'playwright';
const origin='http://127.0.0.1:8080/SoulStream';
const browser=await chromium.launch({headless:true, ...(process.env.CHROMIUM_PATH ? {executablePath:process.env.CHROMIUM_PATH} : {})});
try {
  const releaseEndpoint=/^https:\/\/api\.github\.com\/(repositories\/1358941411|repos\/craftedbysunny\/SoulStream)\/releases\/latest$/;
  const stableFixture={draft:false,prerelease:false,tag_name:'v1.0.326',assets:[{name:'app-release.apk',state:'uploaded',size:100,browser_download_url:'https://github.com/craftedbysunny/SoulStream/releases/download/v1.0.326/app-release.apk'}]};
  for (const [width,height] of [[1440,900],[390,844],[320,720]]) {
    const page=await browser.newPage({viewport:{width,height},reducedMotion:'reduce'});
    const errors=[];
    await page.route(releaseEndpoint,route=>route.fulfill({status:200,contentType:'application/json',headers:{'access-control-allow-origin':'*'},body:JSON.stringify(stableFixture)}));
    page.on('pageerror',e=>errors.push(String(e)));
    await page.goto(origin+'/',{waitUntil:'networkidle'});
    await page.locator('h1').waitFor();
    assert.match(await page.title(),/SoulStream/);
    assert.equal(await page.locator('h1').count(),1);
    assert.equal(await page.evaluate(()=>document.documentElement.scrollWidth<=innerWidth),true,'horizontal overflow');
    assert.ok(await page.locator('[data-astryx-theme]').count()>0,'actual Astryx theme');
    const hero=page.locator('.hero .hero-download');
    assert.match(await page.locator('#main').evaluate(e=>getComputedStyle(e,'::before').backgroundImage),/radial-gradient/);
    assert.equal(await page.locator('#main').evaluate(e=>getComputedStyle(e,'::before').pointerEvents),'none');
    for (const cta of await page.locator('.download-link').all()) assert.match(await cta.getAttribute('href'),/^https:\/\/github\.com\/craftedbysunny\/SoulStream\/releases\/latest\/download\/app-release\.apk$/);
    const sticky=page.locator('.download-link.small');
    assert.ok(await hero.isVisible());
    const ratios=await page.evaluate(()=>{
      const rgb=s=>s.match(/[0-9.]+/g).slice(0,3).map(Number);
      const luminance=c=>rgb(c).map(v=>{v/=255;return v<=0.04045?v/12.92:((v+0.055)/1.055)**2.4}).reduce((a,v,i)=>a+v*[0.2126,0.7152,0.0722][i],0);
      const ratio=(a,b)=>{const x=luminance(a),y=luminance(b);return (Math.max(x,y)+0.05)/(Math.min(x,y)+0.05)};
      const b=getComputedStyle(document.querySelector('.hero .hero-download'));
      const heading=getComputedStyle(document.querySelector('.player-copy h2'));
      const section=getComputedStyle(document.querySelector('.player-section'));
      return [ratio(b.color,b.backgroundColor),ratio(heading.color,section.backgroundColor)];
    });
    assert.ok(ratios.every(r=>r>=4.5),'text contrast too low: '+ratios);
    const initial=await hero.boundingBox();
    assert.ok(initial.y>=0 && initial.y+initial.height<=height,'hero APK link must be above fold');
    assert.ok(await sticky.isVisible());
    assert.match(await sticky.getAttribute('href'),/^https:\/\/github\.com\/craftedbysunny\/SoulStream\/releases\/latest\/download\/app-release\.apk$/);
    assert.match(await sticky.innerText(),/Android/);
    assert.equal(await page.locator('.app-screen').count(),2,'unique focused Home and Now Playing screenshots');
    assert.equal(await page.locator('.preview-card').count(),0,'no repeated standalone photos');
    assert.deepEqual(await page.locator('.showcase-notes h3').allTextContents(),['Lyrics','SoulMate']);
    assert.equal(await page.locator('.hero .brand-poster').count(),0,'keep white campaign outside hero');
    assert.equal(await page.locator('.campaign-feature .brand-poster').count(),1);
    assert.equal(await page.locator('.showcase-poster-wide .brand-poster').count(),1);
    const notes=await page.locator('.showcase-notes').evaluate(e=>getComputedStyle(e).gridTemplateColumns.split(/ +/).length);
    assert.equal(notes,width>340?2:1,'responsive supporting captions');
    const landscape=await page.locator('.showcase-poster-wide .brand-poster img').boundingBox();
    const wrapper=await page.locator('.preview-showcase').boundingBox();
    assert.ok(landscape.width>=wrapper.width*.95,'four-phone poster must occupy full gallery width');
    assert.match(await page.locator('.preview-heading').innerText(),/development preview.*latest Android release/i);
    assert.equal(await page.locator('.brand-poster img').count(),3);
    for(const link of await page.locator('.poster-link,.screen-link').all()){
      assert.match(await link.getAttribute('href'),/^\.\/(posters\/[^\/]+\.png|screens\/[^\/]+\.webp)$/);
      assert.equal(await link.getAttribute('target'),'_blank');
      assert.ok((await link.getAttribute('aria-label')).includes('full-size'));
    }
    assert.equal(await page.locator('.poster-link,.screen-link').count(),5);
    assert.equal(await page.locator('.hero-download').first().evaluate(e=>getComputedStyle(e).transitionDuration),'0s','reduced motion disables tactile motion');
    await page.waitForFunction(()=>document.querySelector('[data-release-version]').textContent==='v1.0.326');
    for(const poster of await page.locator('.brand-poster img').all()) await poster.scrollIntoViewIfNeeded();
    await page.waitForFunction(()=>[...document.querySelectorAll('.brand-poster img')].every(i=>i.complete&&i.naturalWidth>0));
    await page.locator('#player').scrollIntoViewIfNeeded();
    for (const screen of await page.locator('.app-screen').all()) await screen.scrollIntoViewIfNeeded();
    await page.waitForFunction(()=>[...document.querySelectorAll('.app-screen')].every(i=>i.complete && i.naturalWidth>0));
    await page.evaluate(()=>window.scrollTo(0,0));
    await page.waitForTimeout(300);
    if(width===1440)await page.screenshot({path:'marketing-desktop.png',fullPage:true,animations:'disabled'});
    if(width===390)await page.screenshot({path:'marketing-mobile.png',fullPage:true,animations:'disabled'});
    if(width===320)await page.screenshot({path:'marketing-small-mobile.png',animations:'disabled'});
    await page.locator('#faq summary').first().click();
    assert.equal(await page.locator('#faq details').first().evaluate(e=>e.open),true);
    const bounds=await sticky.boundingBox();assert.ok(bounds.y>=0&&bounds.y+bounds.height<=height,'sticky APK visible after scroll');
    assert.deepEqual(errors,[]);
    console.log(width+'px Astryx layout, actual screenshots, FAQ and direct APK CTAs passed');
    await page.close();
  }
  for(const [status,body] of [[403,{}],[200,{...stableFixture,prerelease:true}],[200,{...stableFixture,assets:[]}],[200,{...stableFixture,assets:[{...stableFixture.assets[0],browser_download_url:'https://example.invalid/app-release.apk'}]}]]){
    const fallback=await browser.newPage();
    await fallback.route(releaseEndpoint,route=>route.fulfill({status,contentType:'application/json',headers:{'access-control-allow-origin':'*'},body:JSON.stringify(body)}));
    await fallback.goto(origin+'/',{waitUntil:'networkidle'});
    assert.equal(await fallback.locator('[data-release-version]').innerText(),'Latest stable');
    assert.match(await fallback.locator('.hero-download').first().getAttribute('href'),/^https:\/\/github\.com\/craftedbysunny\/SoulStream\/releases\/latest\/download\/app-release\.apk$/);
    await fallback.close();
  }
  const page=await browser.newPage({viewport:{width:1366,height:900}});
  page.on('pageerror', e=>console.log('Flutter browser page error:', String(e)));
  page.on('requestfailed', r=>console.log('Browser request failed:', new URL(r.url()).hostname, r.failure()?.errorText));
  await page.goto(origin+'/');
  await page.locator('h1').waitFor();
  assert.equal(await page.locator('a[href="player/"]').count(),0);
  assert.ok(!(await page.locator('body').innerText()).toLowerCase().includes('web player'));
  await page.goto(origin+'/player/');
  await page.waitForURL(origin+'/');
  assert.equal((await page.request.get(origin+'/player/main.dart.js')).status(),404);
  const id='Abcd1234EFg';
  for (const [userAgent,width] of [
    ['Mozilla/5.0 (Linux; Android 14; SM-A325F) AppleWebKit/537.36 Chrome/140.0.0.0 Mobile Safari/537.36 Brave/1.80',320],
    ['Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 Chrome/140.0.0.0 Safari/537.36 Brave/1.80',1366]
  ]) {
    const shared=await browser.newPage({viewport:{width,height:844},userAgent});
    const errors=[];
    shared.on('pageerror',e=>errors.push(String(e)));
    for (const route of ['song','test-song']) {
      await shared.goto(origin+'/'+route+'/?v='+id+'&title=%3Cscript%3Eunsafe%3C%2Fscript%3E&artist=Example&redirect=https://example.invalid');
      assert.match(shared.url(),new RegExp('/'+route+'/'));
      assert.equal(await shared.locator('#title').innerText(),'<script>unsafe</script>');
      assert.equal(await shared.locator('#title script').count(),0);
      assert.equal(await shared.locator('#artist').innerText(),'Example');
      assert.equal(await shared.locator('#track-id').innerText(),'Track ID: '+id);
      assert.match(await shared.locator('#message').innerText(),/supplied by the sender/);
      assert.match(await shared.locator('.primary').getAttribute('href'),/^https:\/\/github\.com\/craftedbysunny\/SoulStream\/releases\/latest\/download\/app-release\.apk$/);
      assert.ok(await shared.locator('.primary').isVisible());
      assert.equal(await shared.evaluate(()=>document.documentElement.scrollWidth<=innerWidth),true);
      await shared.screenshot({path:'marketing-shared-'+route+'-'+width+'.png'});
      for(const invalid of ['?v='+id+'&v='+id,'?v=https://example.invalid','?v='+id+'%0A']){
        await shared.goto(origin+'/'+route+'/'+invalid);
        assert.match(await shared.locator('#message').innerText(),/invalid or incomplete/);
        assert.equal(await shared.locator('#track-id').isVisible(),false);
      }
    }
    assert.deepEqual(errors,[]);
    await shared.close();
  }
  console.log('Android-only landing, exact shared tracks, safe invalid links, retired player passed');
  await page.close();
} finally { await browser.close(); }
