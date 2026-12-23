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
const repo='https://github.com/Sunny121-099/SoulStream';
const releaseApi='https://api.github.com/repositories/1358941411/releases/latest';
const canonicalReleaseApi='https://api.github.com/repos/Sunny121-099/SoulStream/releases/latest';
const latest=repo+'/releases/latest';
const download=latest+'/download/app-release.apk';
function verifiedVersion(value){
  if (!value || value.draft!==false || value.prerelease!==false || typeof value.tag_name!=='string' || !/^v\d+\.\d+\.\d+$/.test(value.tag_name)) return null;
  const apk=(Array.isArray(value.assets)?value.assets:[]).filter(a=>a?.name==='app-release.apk' && a.state==='uploaded' && a.size>0);
  if (apk.length!==1) return null;
  try {
    const url=new URL(apk[0].browser_download_url);
    const pathname='/Sunny121-099/SoulStream/releases/download/'+value.tag_name+'/app-release.apk';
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
  return <figure className={'brand-poster'+(hero?' brand-poster-hero':'')}><img src={'./posters/'+name+'.png'} alt={alt} width="2720" height="1530" loading={hero?'eager':'lazy'} decoding={hero?'sync':'async'}/><figcaption>{caption}</figcaption></figure>;
}

const theme=defineTheme({name:'SoulStream',extends:neutralTheme,tokens:{'--color-accent':['#b83929','#f48b79'],'--color-accent-muted':['#f2d9d0','#623f38'],'--color-background-surface':['#f6f4ee','#192323'],'--color-text-primary':['#172423','#f4f1ea']}});
function Download({small=false}){return <Button href={download} label={small?'Android APK':'Download for Android'} variant="primary" size="lg" className={small?'download-link small':'download-link hero-download'} endContent={<span aria-hidden="true">↓</span>}/>;}
const features=[['Your listening habits','Recommendations begin with the songs and artists you already enjoy.'],['Time, weather and place','Optional context helps shape your picks, from sunny mornings to quieter evenings.'],['AI-assisted discovery','When enabled and configured, AI helps rank relevant music without replacing your personal taste.']];
function Screen({kind,alt,caption,dark=false,preview=false}){return <figure className="screen"><div className={'screen-wrap'+(dark?' dark':'')}><img className="app-screen" src={'./screens/'+kind+'.webp'} alt={alt} loading={dark?'lazy':'eager'}/><div className="screen-detail" aria-hidden="true"><img src={'./screens/'+kind+'.webp'} alt="" loading={dark?'lazy':'eager'}/><span>{dark?'Player detail':'Evening detail'}</span></div></div><figcaption><span>{caption}</span><span>{preview?'Development preview':'Actual app screen'}</span></figcaption></figure>;}
function App(){const release=useLatestVersion();return <Theme theme={theme} mode="light"><a className="skip-link" href="#main">Skip to content</a>
<header className="site-head"><div className="wrap navigation"><a className="brand" href="#main" aria-label="SoulStream home"><img src="./brand-icon.svg" alt="" width="46" height="46"/>SoulStream</a><nav aria-label="Main navigation"><Link href="#discovery">Discovery</Link><Link href="#player">Player</Link><Link href="#faq">FAQ</Link></nav><Download small/></div></header>
<main id="main"><section className="wrap hero"><div className="hero-copy"><p className="eyebrow">INDEPENDENT · OPEN SOURCE · ANDROID</p><h1>A soundtrack<br/>for your day<span>.</span></h1><p className="lead">Discover music shaped by what you love. Optional AI-assisted recommendations, local weather, time of day and location make it feel more personal.</p><div className="hero-action"><Download/><p>Free Android APK · <span data-release-version aria-live="polite">{release||'Latest stable'}</span></p></div><Link href={latest} hasUnderline>Release notes &amp; checksums</Link></div><Poster hero name="soulstream-pearl-white" alt="SoulStream pearl-white campaign artwork featuring the app logo and three music app screens" caption="SoulStream · Android"/></section>
<section id="discovery" className="wrap discovery"><div className="intro"><p className="eyebrow">THE SOULSTREAM DIFFERENCE</p><h2>Discovery with a sense of context.</h2><p className="section-description">Your music should feel personal, not random. Choose which context you share. Your taste comes first.</p></div><div className="feature-list">{features.map(([title,description],i)=><article key={title}><span className="feature-num">0{i+1}</span><h3>{title}</h3><p>{description}</p></article>)}</div><div className="discovery-poster"><Poster name="soulstream-discovery-library" alt="SoulStream discovery and library promotional showcase" caption="Discover something new · Build your library"/></div></section>
<section id="player" className="player-section"><div className="wrap player-grid"><Screen kind="player" alt="Real SoulStream full player showing album artwork, track information, playback and volume controls" caption="02 / Now playing" dark/><div className="player-copy"><p className="eyebrow">THE LISTENING EXPERIENCE</p><h2>Let the music take the screen.</h2><p>Keep your attention on the song, with controls that feel familiar and useful.</p><ul>{['Synced lyrics','Smart AutoPlay and queues','Offline playback & downloads where available','Customizable streaming audio quality','Background playback'].map(s=><li key={s}>{s}</li>)}</ul></div></div></section>
<section className="wrap preview-showcase" id="app-preview" aria-labelledby="preview-title"><div className="preview-heading"><div><p className="eyebrow">A CLOSER LOOK</p><h2 id="preview-title">More ways to feel the music.</h2></div><p className="section-description">Actual development preview screenshots. Some features and visuals may differ from the latest Android release.</p></div><div className="showcase-poster-grid"><Poster name="soulstream-ui-showcase" alt="SoulStream interface and music player promotional showcase" caption="Made for your listening experience"/><Screen preview kind="home-preview" alt="Real SoulStream Home screen showing evening weather, Quick Picks and the mini player" caption="01 / Home"/></div><div className="preview-grid">{[
['soul','Soul','Personalized mixes shaped by your listening habits and context.','Soul tab with late-night mix and recommendations'],
['lyrics','Lyrics','Follow the words while you listen, with lyrics presentation controls.','Full player with synced lyrics and visible source credit'],
['soulmate','Soulmate','A preview of private rooms for shared playback.','Soulmate room entry with Generate Code and Join Code controls']
].map(([kind,title,description,alt])=><article className="preview-card" key={kind}><figure><div className={'preview-frame '+kind}><img className="app-screen" src={'./screens/'+kind+'-preview.webp'} alt={alt} loading="lazy"/></div><figcaption><h3>{title}</h3><p>{description}</p></figcaption></figure></article>)}</div></section>
<section id="faq" className="wrap faq"><div><p className="eyebrow">GOOD TO KNOW</p><h2>Before you listen.</h2></div><div className="faq-list"><details><summary>Do I need to enable location or weather?</summary><p>No. The contextual features are optional. You can use SoulStream without sharing your location.</p></details><details><summary>How do I install the app?</summary><p>Download the official Android APK above and follow Android’s installation prompt. Use the official SoulStream GitHub release.</p></details><details><summary>Is SoulStream affiliated with YouTube or Google?</summary><p>No. SoulStream is an independent open-source music client. It is not affiliated with or endorsed by YouTube or Google.</p></details><details><summary>Can I see the source code?</summary><p>Yes. The project is available on <Link href={repo} hasUnderline>GitHub</Link>.</p></details></div></section>
<section className="wrap closing"><div><p className="eyebrow">READY TO LISTEN?</p><h2>Make today sound like you.</h2></div><Download/></section></main><footer className="wrap footer"><div><img src="./brand-icon.svg" alt="" width="38" height="38"/>Built by Sunny Das</div><p>Independent project · Android · Open source</p><Link href={repo} hasUnderline>GitHub repository</Link></footer></Theme>;}
createRoot(document.getElementById('root')).render(<App/>);
