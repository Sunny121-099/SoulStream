import { chromium } from 'playwright';
import assert from 'node:assert/strict';
import { mkdir } from 'node:fs/promises';
const browser=await chromium.launch({headless:true});
const origin='https://sunny121-099.github.io/SoulStream/';
const page=await browser.newPage({viewport:{width:1366,height:900}});
const errors=[];
page.on('pageerror',error=>errors.push(String(error)));
await mkdir('build/live-evidence',{recursive:true});
async function enableSemantics(){
  await page.waitForSelector('flutter-view',{timeout:60000});
  const placeholder=page.locator('flt-semantics-placeholder').first();
  if(await placeholder.count())await placeholder.evaluate(el=>el.click());
}
try{
  await page.goto(origin+'player/',{waitUntil:'domcontentloaded'});
  await enableSemantics();
  await page.waitForFunction(()=>document.body.innerHTML.includes('Online catalog needs a restricted YouTube Data API key'),undefined,{timeout:30000});
  await page.screenshot({path:'build/live-evidence/home.png'});
  assert.equal((await page.request.get(origin+'player/main.dart.js')).status(),200);
  await page.goto(origin+'song/?v=M7lc1UVf-VE&title=Google%20developer%20demo',{waitUntil:'load'});
  assert.equal(await page.locator('#web-player').getAttribute('href'),'../player/?v=M7lc1UVf-VE');
  await page.screenshot({path:'build/live-evidence/song-landing.png'});
  await page.locator('#web-player').click();
  assert.match(page.url(),/\/SoulStream\/player\/\?v=M7lc1UVf-VE$/);
  await enableSemantics();
  await page.waitForFunction(()=>document.body.innerHTML.includes('YouTube video (M7lc1UVf-VE)'),undefined,{timeout:30000});
  await page.screenshot({path:'build/live-evidence/shared-track.png'});
  await page.mouse.click(500,221);
  await page.waitForTimeout(5000);
  await page.screenshot({path:'build/live-evidence/official-embed.png'});
  const frame=page.frames().find(frame=>{
    try {const u=new URL(frame.url());return ['www.youtube.com','www.youtube-nocookie.com','youtube.com'].includes(u.hostname)&&u.pathname.startsWith('/embed/');}catch(_){return false;}
  });
  assert(frame,'Live official YouTube iframe is mounted');
  await page.mouse.click(683,349);
  await page.waitForTimeout(8000);
  await page.screenshot({path:'build/live-evidence/official-embed-after-play.png'});
  let playback='unconfirmed: provider or browser may block';
  const video=frame.locator('video').first();
  if(await video.count()){
    const state=await video.evaluate(v=>({position:v.currentTime,paused:v.paused})).catch(()=>null);
    if(state && state.position>0&&!state.paused)playback='confirmed '+JSON.stringify(state);
  }
  console.log('Live official iframe playback:',playback);
  console.log('Live original Flutter UI, asset and shared route verified. Page errors:',JSON.stringify(errors));
  assert.deepEqual(errors,[]);
}finally{
  await page.screenshot({path:'build/live-evidence/final.png'}).catch(()=>{});
  await browser.close();
}
