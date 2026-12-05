import assert from 'node:assert/strict';
import {existsSync, readFileSync} from 'node:fs';
import test from 'node:test';
import {runInNewContext} from 'node:vm';

test('starter links open shipped scores or the matching video lesson', async () => {
  const dist = new URL('../dist/', import.meta.url);
  const context = {
    fetch: async path => {
      const url = new URL(path, dist);
      return {
        ok: existsSync(url),
        text: async () => readFileSync(url, 'utf8'),
        json: async () => JSON.parse(readFileSync(url, 'utf8'))
      };
    }
  };
  context.window = context;
  for (const path of ['fingerings.js', 'tabs.js', 'artwork.js']) {
    runInNewContext(readFileSync(new URL(path, dist), 'utf8'), context);
  }
  const reader = context.TabReader;
  const songs = await reader.seeds();
  const melody = songs.find(song => song.id === 'hey-jude-beginner');
  const accompaniment = songs.find(song => song.id === 'hey-jude-the-beatles');
  assert.ok(melody.sections.length);
  assert.equal(reader.arrangementRating(melody).playingStyle, 'Single-note melody');
  assert.equal(context.FretArtwork[melody.id], context.FretArtwork[accompaniment.id]);
  assert.equal(reader.tutorialURL(melody), 'https://www.youtube.com/watch?v=V_EdincAbjk');
  assert.equal(reader.referencePDF(melody), null);
  assert.equal(reader.tutorialURL(accompaniment), null);
  assert.equal(reader.referencePDF(accompaniment), 'assets/tabs/hey-jude.pdf');
  for (const song of songs) {
    const path = reader.referencePDF(song);
    if (path) assert.ok(existsSync(new URL(path, dist)), path);
  }
});
