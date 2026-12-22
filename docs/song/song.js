const idPattern = /^[A-Za-z0-9_-]{11}$/;

// Android verified App Links can intercept the original HTTPS URL before
// this page loads. The web fallback never probes installed applications,
// starts an intent, trusts sender-supplied titles, or changes host.
export function sharedSongLinks(search) {
  const params = new URLSearchParams(search);
  const ids = params.getAll('v');
  if (ids.length !== 1 || ids[0].length !== 11 || !idPattern.test(ids[0])) return null;
  const id = ids[0];
  return { id, webPlayer: '/SoulStream/player/?v=' + encodeURIComponent(id) };
}

if (typeof document !== 'undefined') {
  const song = sharedSongLinks(location.search);
  if (song) {
    location.replace(song.webPlayer);
  } else {
    document.getElementById('message').textContent =
      'This song link is invalid or incomplete. Ask the sender for a new link.';
  }
}
