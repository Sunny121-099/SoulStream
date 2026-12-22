import assert from 'node:assert/strict';
import { chromium } from 'playwright';
const base='http://127.0.0.1:8080/player/';
const browser=await chromium.launch({headless:true,args:['--no-sandbox']});
const page=await browser.newPage({viewport:{width:1280,height:800}});
const api='https://api.audius.co/v1/';
const wav=Buffer.alloc(44+16000);
wav.write('RIFF',0); wav.writeUInt32LE(wav.length-8,4); wav.write('WAVEfmt ',8);
wav.writeUInt32LE(16,16); wav.writeUInt16LE(1,20); wav.writeUInt16LE(1,22);
wav.writeUInt32LE(8000,24); wav.writeUInt32LE(16000,28); wav.writeUInt16LE(2,32); wav.writeUInt16LE(16,34); wav.write('data',36); wav.writeUInt32LE(wav.length-44,40);
for(let i=0;i<8000;i++)wav.writeInt16LE(Math.round(Math.sin(i/8000*440*2*Math.PI)*1000),44+2*i);
const fixture=[
{id:'abc123',title:'Rainy fixture',user:{name:'Fixture artist'},duration:1,is_streamable:true,permalink:'/fixture/rain'},
{id:'def456',title:'Next fixture',user:{name:'Fixture artist'},duration:1,is_streamable:true},
{id:'gated',title:'Gated fixture',access:{stream:false}},
{id:'bad/id',title:'Bad ID fixture'},
{id:'abc123',title:'Duplicate'}
];
await page.route(api+'**', async route=>{
  if(route.request().url().endsWith('/stream'))return route.fulfill({body:wav,contentType:'audio/wav',headers:{'Access-Control-Allow-Origin':'*'}});
  return route.fulfill({json:{data:fixture},headers:{'Access-Control-Allow-Origin':'*'}});
});
await page.goto(base);
await page.getByText('2 public tracks found.').waitFor();
assert.equal(await page.locator('#results .track').count(),2);
await page.getByRole('searchbox').fill('rain');
await page.getByRole('button',{name:'Search',exact:true}).click();
await page.getByRole('button',{name:'Play Rainy fixture'}).click();
await page.waitForFunction(()=>document.querySelector('#audio').currentTime>0,{},{timeout:10000});
assert.equal(await page.locator('#title').textContent(),'Rainy fixture');
await page.getByRole('button',{name:'Next ⏭'}).click();
assert.equal(await page.locator('#title').textContent(),'Next fixture');
await page.locator('#local').setInputFiles({name:'local-fixture.wav',mimeType:'audio/wav',buffer:wav});
await page.getByRole('button',{name:'Play local-fixture.wav'}).click();
await page.waitForFunction(()=>document.querySelector('#audio').currentTime>0,{},{timeout:10000});
assert.equal(await page.locator('#artist').textContent(),'Local audio · Local file');
await page.locator('#videoUrl').fill('https://evil.example/watch?v=M7lc1UVf-VE');
await page.getByRole('button',{name:'Open',exact:true}).click();
assert.equal(await page.locator('#video iframe').count(),0);
await page.route('https://www.youtube.com/embed/**',r=>r.fulfill({contentType:'text/html',body:'fixture embed'}));
await page.locator('#videoUrl').fill('https://www.youtube.com/watch?v=M7lc1UVf-VE');
await page.getByRole('button',{name:'Open',exact:true}).click();
assert.equal(await page.locator('#video iframe').getAttribute('src'),'https://www.youtube.com/embed/M7lc1UVf-VE');
await page.setViewportSize({width:390,height:844});
assert(await page.evaluate(()=>document.documentElement.scrollWidth<=window.innerWidth));
console.log('Browser smoke passed: search, filtering, dedup, audio, next, local audio, URL validation, responsive flow.');
await page.screenshot({path:'web-player-mobile.png',fullPage:true});
await page.unrouteAll();
await page.setViewportSize({width:1280,height:800});
await page.goto(base);
await page.getByRole('searchbox').fill('lofi');
await page.getByRole('button',{name:'Search',exact:true}).click();
try{
  await page.waitForFunction(()=>document.querySelectorAll('#results .track').length>0,{}, {timeout:20000});
  console.log('LIVE_CATALOG: browser search success, tracks',await page.locator('#results .track').count());
  await page.getByRole('button',{name:/^Play /}).first().click();
  await page.waitForFunction(()=>document.querySelector('#audio').currentTime>0,{}, {timeout:15000});
  console.log('LIVE_PLAYBACK: official Audius stream played in Chromium');
}catch(err){console.log('LIVE_CHECK_UNVERIFIED:',await page.locator('#status').textContent(),await page.locator('#playStatus').textContent(),err.message.split('\n')[0]);}
await page.screenshot({path:'web-player-desktop.png',fullPage:true});
await browser.close();
