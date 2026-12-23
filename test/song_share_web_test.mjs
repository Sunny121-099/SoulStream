import {readFile} from 'node:fs/promises';
import assert from 'node:assert/strict';
import {test} from 'node:test';
const script = await readFile(new URL('../docs/song/song.js',import.meta.url),'utf8');
const {sharedSongLinks} = await import('data:text/javascript;base64,'+Buffer.from(script).toString('base64'));

test('exact ID makes explicit stable package intent and official fallback', () => {
  const value = sharedSongLinks('?v=12345678901&title=A%20%26%20B&artist=Foo');
  assert.equal(value.title,'A & B');
  assert.equal(value.official,'https://music.youtube.com/watch?v=12345678901');
  assert.equal(value.webPlayer,'../player/?v=12345678901');
  assert.match(value.androidIntent,/intent:\/\/song\/\?v=12345678901#Intent;scheme=soulstream;package=com\.soulstream\.app;/);
  assert.match(value.androidIntent,/S\.browser_fallback_url=https%3A%2F%2Fgithub\.com%2Fcraftedbysunny%2FSoulStream%2Freleases%2Flatest;end;$/);
});
test('malformed, duplicate and arbitrary URLs do not generate any playback action', () => {
  for (const query of ['', '?v=', '?v=short', '?v=12345678901&v=00000000000',
      '?v=https://example.test', '?v=12345678901%2F', '?v=12345678901%0A', '?v=12345678901%23Intent']) {
    assert.equal(sharedSongLinks(query),null,query);
  }
});
test('labels bounded and cannot change playback identity or URL', () => {
  const result = sharedSongLinks('?v=12345678901&title='+encodeURIComponent('<script>test</script>'.repeat(100)));
  assert.equal(Array.from(result.title).length,120);
  assert.equal(result.official,'https://music.youtube.com/watch?v=12345678901');
  assert.ok(!result.androidIntent.includes('script'));
  assert.ok(script.includes('textContent = song.title'));
});

test('exact migrated host chooses canonical new download action and same native scheme', () => {
  const next = sharedSongLinks('?v=12345678901','craftedbysunny.github.io');
  assert.equal(next.download,'https://github.com/craftedbysunny/SoulStream/releases/latest');
  assert.match(next.androidIntent,/package=com\.soulstream\.app;S\.browser_fallback_url=https%3A%2F%2Fgithub\.com%2Fcraftedbysunny%2FSoulStream%2Freleases%2Flatest;end;$/);
  assert.equal(sharedSongLinks('?v=12345678901','craftedbysunny.github.io.evil.test').download,
    'https://github.com/craftedbysunny/SoulStream/releases/latest');
});
