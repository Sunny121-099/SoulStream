const idPattern = /^[A-Za-z0-9_-]{11}$/;
const clean = (value) => Array.from((value || '').replace(/[\u0000-\u001f\u007f]/g, ' ').trim()).slice(0, 120).join('');

// Verified Android App Links may intercept this HTTPS URL before it loads.
// Without interception, show sender-supplied metadata as text only; never
// redirect or create an intent from a query parameter.
export function sharedSongLinks(search) {
  const params = new URLSearchParams(search);
  const ids = params.getAll('v');
  if (ids.length !== 1 || !idPattern.test(ids[0]) || ids[0].length !== 11) return null;
  return { id: ids[0], title: clean(params.get('title')), artist: clean(params.get('artist')) };
}

if (typeof document !== 'undefined') {
  const song = sharedSongLinks(location.search);
  const message = document.getElementById('message');
  if (song) {
    const title = document.getElementById('title');
    title.textContent = song.title || 'Shared track';
    const artist = document.getElementById('artist');
    artist.textContent = song.artist;
    artist.hidden = !song.artist;
    const id = document.getElementById('track-id');
    id.textContent = 'Track ID: ' + song.id;
    id.hidden = false;
    message.textContent = (song.title || song.artist ? 'Track details supplied by the sender. ' : '') + 'Listen using SoulStream for Android.';
  } else {
    message.textContent = 'This song link is invalid or incomplete. Ask the sender for a new link.';
  }
}
