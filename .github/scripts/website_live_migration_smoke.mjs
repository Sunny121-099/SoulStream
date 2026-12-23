import assert from 'node:assert/strict';
import {chromium} from 'playwright';
const origin='https://craftedbysunny.github.io/SoulStream/';
const repo='https://github.com/craftedbysunny/SoulStream';
const download=repo+'/releases/latest/download/app-release.apk';
const headers={Accept:'application/vnd.github+json'};
if(process.env.SOULSTREAM_GITHUB_TOKEN)headers.Authorization='Bearer '+process.env.SOULSTREAM_GITHUB_TOKEN;
const response=await fetch('https://api.github.com/repos/craftedbysunny/SoulStream/releases/latest',{headers});
assert.equal(response.status,200);
const release=await response.json();
assert.equal(release.draft,false);
assert.equal(release.prerelease,false);
assert.match(release.tag_name,/^v\d+\.\d+\.\d+$/);
const asset=release.assets.filter(a=>a.name==='app-release.apk'&&a.state==='uploaded'&&a.size>0);
assert.equal(asset.length,1);
assert.equal(asset[0].browser_download_url,repo+'/releases/download/'+release.tag_name+'/app-release.apk');
console.log('Canonical public latest stable release:',release.tag_name);
const browser=await chromium.launch({headless:true});
try {
  for(const [width,height] of [[1440,900],[390,844]]){
    const page=await browser.newPage({viewport:{width,height},reducedMotion:'reduce'});
    let ready=false;
    for(let attempt=0;attempt<5&&!ready;attempt++){
      try{
        await page.goto(origin,{waitUntil:'domcontentloaded',timeout:20000});
        await page.locator('h1').waitFor({timeout:10000});
        ready=(await page.locator('h1').innerText()).includes('Music should');
      }catch{}
      if(!ready&&attempt<4)await new Promise(r=>setTimeout(r,3500));
    }
    assert.ok(ready,'renamed public domain did not load the expected homepage');
    assert.equal(await page.locator('link[rel=canonical]').getAttribute('href'),origin);
    for(const cta of await page.locator('.download-link').all())assert.equal(await cta.getAttribute('href'),download);
    assert.equal(await page.locator('.download-link').count(),3);
    await page.waitForFunction(expected=>document.querySelector('[data-release-version]')?.textContent===expected,release.tag_name,{timeout:12000});
    for(const img of await page.locator('.brand-poster img,.app-screen').all())await img.scrollIntoViewIfNeeded();
    await page.waitForFunction(()=>[...document.querySelectorAll('.brand-poster img,.app-screen')].every(i=>i.complete&&i.naturalWidth>0));
    assert.equal(await page.locator('.brand-poster img').count(),3);
    assert.equal(await page.locator('.app-screen').count(),2);
    assert.equal(await page.evaluate(()=>document.documentElement.scrollWidth<=innerWidth),true);
    console.log(width+'px live renamed site: correct design, '+release.tag_name+', and all official APK links.');
    await page.goto(origin+'song/?v=Abcd1234EFg&title=Test&artist=Example');
    assert.equal(await page.locator('#track-id').innerText(),'Track ID: Abcd1234EFg');
    assert.equal(await page.locator('.primary').getAttribute('href'),download);
    await page.close();
  }
} finally {await browser.close();}
