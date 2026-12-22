const idPattern = /^[A-Za-z0-9_-]{11}$/;
const clean = (text) => Array.from((text ?? '').replace(/[\u0000-\u001f\u007f]/g, ' ').trim()).slice(0, 120).join('');

export function sharedSongLinks(search) {
  const params = new URLSearchParams(search);
  const ids = params.getAll('v');
  if (ids.length !== 1 || ids[0].length !== 11 || !idPattern.test(ids[0])) return null;
  const id = ids[0];
  const fallback = 'https://github.com/Sunny121-099/SoulStream/releases/latest';
  return {
    id, title: clean(params.get('title')), artist: clean(params.get('artist')),
    androidIntent: 'intent://song/?v=' + id +
      '#Intent;scheme=soulstream;package=com.soulstream.app;S.browser_fallback_url=' +
      encodeURIComponent(fallback) + ';end;',
    webPlayer: '../player/?v=' + id,
    official: 'https://music.youtube.com/watch?v=' + id,
  };
}

if (typeof document !== 'undefined') {
  const song = sharedSongLinks(location.search);
  const message = document.getElementById('message');
  if (song) {
    // Sender-supplied labels are display hints only; never interpreted as HTML.
    document.getElementById('title').textContent = song.title || 'Shared song';
    document.getElementById('artist').textContent = song.artist;
    const open = document.getElementById('open');
    if (/Android/i.test(navigator.userAgent)) {
      open.href = song.androidIntent;
      open.hidden = false;
    }
    const webPlayer = document.getElementById('web-player');
    webPlayer.href = song.webPlayer;
    webPlayer.hidden = false;
    const official = document.getElementById('official');
    official.href = song.official;
    official.hidden = false;
  } else {
    message.textContent = 'This song link is invalid or incomplete. Ask the sender for a new link.';
  }
}
