import React from 'react';
import {createRoot} from 'react-dom/client';
import '@astryxdesign/core/reset.css';
import '@astryxdesign/core/astryx.css';
import '@astryxdesign/theme-neutral/theme.css';
import '@astryxdesign/theme-neutral/fonts.css';
import {Theme,defineTheme} from '@astryxdesign/core/theme';
import {neutralTheme} from '@astryxdesign/theme-neutral/built';
import {Button} from '@astryxdesign/core/Button';
import {Link} from '@astryxdesign/core/Link';
import './site.css';
const repo='https://github.com/craftedbysunny/SoulStream';
const releaseApi='https://api.github.com/repositories/1358941411/releases/latest';
const canonicalReleaseApi='https://api.github.com/repos/craftedbysunny/SoulStream/releases/latest';
const latest=repo+'/releases/latest';
const download=latest+'/download/app-release.apk';
function verifiedVersion(value){
  if (!value || value.draft!==false || value.prerelease!==false || typeof value.tag_name!=='string' || !/^v\d+\.\d+\.\d+$/.test(value.tag_name)) return null;
  const apk=(Array.isArray(value.assets)?value.assets:[]).filter(a=>a?.name==='app-release.apk' && a.state==='uploaded' && a.size>0);
  if (apk.length!==1) return null;
  try {
    const url=new URL(apk[0].browser_download_url);
    const pathname='/craftedbysunny/SoulStream/releases/download/'+value.tag_name+'/app-release.apk';
    if(url.origin!=='https://github.com'||url.pathname.toLowerCase()!==pathname.toLowerCase()||url.search||url.hash||url.username||url.password) return null;
  } catch {return null;}
  return value.tag_name;
}
function useLatestVersion(){
  const [release,setRelease]=React.useState(null);
  React.useEffect(()=>{
    const controller=new AbortController();
    const timer=setTimeout(()=>controller.abort(),5000);
    const check=async endpoint=>{
      try {
        const response=await fetch(endpoint,{headers:{Accept:'application/vnd.github+json'},signal:controller.signal,cache:'no-store',credentials:'omit'});
        return response.ok?verifiedVersion(await response.json()):null;
      } catch {return null;}
    };
    (async()=>{
      const version=await check(releaseApi)||(!controller.signal.aborted?await check(canonicalReleaseApi):null);
      if(!controller.signal.aborted)setRelease(version);
    })().finally(()=>clearTimeout(timer));
    return ()=>{clearTimeout(timer);controller.abort();};
  },[]);
  return release;
}
function Poster({name,alt,caption,hero=false}){
  const src='./posters/'+name+'.png';
  return <figure className={'brand-poster'+(hero?' brand-poster-hero':'')}><a className="poster-link" href={src} target="_blank" rel="noopener" aria-label={'View full-size image: '+alt+' (opens in a new tab)'}><img src={src} alt={alt} width="2720" height="1530" loading={hero?'eager':'lazy'} decoding={hero?'sync':'async'}/></a><figcaption>{caption}</figcaption></figure>;
}

const theme=defineTheme({name:'SoulStream',extends:neutralTheme,tokens:{'--color-accent':['#b83929','#f48b79'],'--color-accent-muted':['#f2d9d0','#623f38'],'--color-background-surface':['#f6f4ee','#192323'],'--color-text-primary':['#172423','#f4f1ea']}});
function Download({small=false}){return <Button href={download} label={small?'Android APK':'Get the Android app'} variant="primary" size="lg" className={small?'download-link small':'download-link hero-download'} endContent={<span aria-hidden="true">↓</span>}/>;}
const features=[['Your taste comes first','The songs and artists you already enjoy help shape what plays next.'],['Match the moment','Sunny morning? Late night? If you want, let time, weather and location help find a song that fits.'],['A little help finding the next song','If you set up and enable AI recommendations, they can help you discover something new. Your taste still comes first.']];
function Screen({kind,alt,caption,dark=false,preview=false}){return <figure className="screen"><a className={'screen-wrap screen-link'+(dark?' dark':'')} href={'./screens/'+kind+'.webp'} target="_blank" rel="noopener" aria-label={'View full-size screenshot: '+caption+' (opens in a new tab)'}><img className="app-screen" src={'./screens/'+kind+'.webp'} alt={alt} loading={dark?'lazy':'eager'}/><div className="screen-detail" aria-hidden="true"><img src={'./screens/'+kind+'.webp'} alt="" loading={dark?'lazy':'eager'}/><span>{dark?'Player detail':'Evening detail'}</span></div></a><figcaption><span>{caption}</span><span>{preview?'Development preview':'Actual app screen'}</span></figcaption></figure>;}
function App(){const release=useLatestVersion();return <Theme theme={theme} mode="light"><a className="skip-link" href="#main">Skip to content</a>
<header className="site-head"><div className="wrap navigation"><a className="brand" href="#main" aria-label="SoulStream home"><img src="./brand-icon.svg" alt="" width="46" height="46"/>SoulStream</a><nav aria-label="Main navigation"><Link href="#discovery">Find music</Link><Link href="#player">Player</Link><Link href="#faq">FAQ</Link></nav><Download small/></div></header>
<main id="main"><section className="wrap hero"><div className="hero-copy"><p className="eyebrow">HEY, MEET SOULSTREAM · ANDROID</p><h1>Music should<br/>just feel right<span>.</span></h1><p className="lead">Okay, here's the thing. Some days you need energy. Some days you just need your song. SoulStream helps you find what feels right, with your taste first.</p><div className="hero-action"><Download/><p>Free Android APK · <span data-release-version aria-live="polite">{release||'Latest stable'}</span></p></div><Link href={latest} hasUnderline>See what's new &amp; checksums</Link></div><Screen preview kind="home-preview" alt="Real SoulStream Home screen showing weather, Quick Picks and the mini player" caption="01 / Home"/></section>
<section id="discovery" className="wrap discovery"><div className="intro"><p className="eyebrow">FIND SOMETHING GOOD</p><h2>The next great song might surprise you.</h2><p className="section-description">A good recommendation shouldn't feel random. You decide which context to share, and you can always search for exactly what you want.</p></div><div className="feature-list">{features.map(([title,description],i)=><article key={title}><span className="feature-num">0{i+1}</span><h3>{title}</h3><p>{description}</p></article>)}</div><div className="discovery-poster"><Poster name="soulstream-discovery-library" alt="SoulStream discovery and library promotional showcase" caption="Found a song you love? Keep it."/><p className="discovery-note">Soul mixes are shaped by what you listen to and the context you choose.</p></div></section>
<section id="player" className="player-section"><div className="wrap player-grid"><Screen kind="player" alt="Real SoulStream full player showing album artwork, track information, playback and volume controls" caption="02 / Now playing" dark/><div className="player-copy"><p className="eyebrow">NOW PLAYING</p><h2>One song. All your attention.</h2><p>I wanted the player to feel simple: the artwork, the words and the controls you actually use.</p><ul>{['Synced lyrics','Smart AutoPlay and queues','Offline playback & downloads where available','Customizable streaming audio quality','Background playback'].map(s=><li key={s}>{s}</li>)}</ul></div></div></section>
<section className="wrap preview-showcase" id="app-preview" aria-labelledby="preview-title"><div className="preview-heading"><div><p className="eyebrow">A FEW MORE THINGS</p><h2 id="preview-title">Here’s what else you can do.</h2></div><p className="section-description">These are real development preview screenshots. The latest Android release might look a little different.</p></div><div className="showcase-poster-wide"><Poster name="soulstream-ui-showcase" alt="SoulStream interface and music player promotional showcase" caption="A little look around SoulStream."/></div><div className="showcase-notes"><article><h3>Lyrics</h3><p>Sing along with synced lyrics when they're available. Pick a style you like.</p></article><article><h3>SoulMate</h3><p>Music sounds better with friends. Preview private rooms for shared playback.</p></article></div></section>
<section id="faq" className="wrap faq"><div><p className="eyebrow">QUICK QUESTIONS</p><h2>A few things you might ask.</h2></div><div className="faq-list"><details><summary>Do I have to share my location?</summary><p>Nope. Location and weather features are optional. SoulStream works without sharing your location.</p></details><details><summary>How do I get it on my phone?</summary><p>Get the official Android APK using the button above, open the file and follow Android’s installation prompt. Only download it from the official SoulStream GitHub release.</p></details><details><summary>Is this made by YouTube or Google?</summary><p>No. SoulStream is an independent, open-source music client. It's not affiliated with or endorsed by YouTube or Google.</p></details><details><summary>Can I look at the code?</summary><p>Yep! You can explore the open-source project on <Link href={repo} hasUnderline>GitHub</Link>.</p></details></div></section>
<section className="wrap campaign-feature" aria-label="SoulStream brand showcase"><Poster name="soulstream-pearl-white" alt="SoulStream pearl-white campaign artwork featuring the app logo and three music app screens" caption="SoulStream · Android"/></section>
<section className="wrap closing"><div><p className="eyebrow">GIVE IT A GO</p><h2>Want to give it a listen?</h2></div><Download/></section></main><footer className="wrap footer"><div><img src="./brand-icon.svg" alt="" width="38" height="38"/>Made by Sunny Das</div><p>Independent · Android · Open source</p><Link href={repo} hasUnderline>GitHub repository</Link></footer></Theme>;}
createRoot(document.getElementById('root')).render(<App/>);
