import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {runInNewContext} from 'node:vm';
import test from 'node:test';

const window = {};
runInNewContext(readFileSync(new URL('../dist/chord-reader.js', import.meta.url), 'utf8'), {window});
const {parse} = window.ChordReader;
const numericTab = ['e|--0--|','B|--1--|','G|--0--|','D|--2--|','A|--3--|','E|-----|'].join('\n');

test('waits for meaningful chord notation instead of replacing plain numeric tab', () => {
  assert.equal(parse(numericTab), null);
  assert.equal(parse('Bars 1–2\n' + numericTab), null);
  assert.equal(parse('Just a plain note'), null);
});

test('retains chord placement in a paired chord and lyric line', () => {
  const result = parse('C       G\nPlay it softly');
  assert.equal(result.hasLyrics, true);
  assert.match(result.html, /fr-guide-chord">C<\/span><\/span><span class="fr-guide-word-text">Play/);
  assert.match(result.html, /fr-guide-chord">G<\/span><\/span><span class="fr-guide-word-text">softly/);
});

test('supports inline symbols and changes within a word', () => {
  const result = parse('[Am]Fire[F]light [G]fades');
  assert.match(result.html, /fr-guide-chord">Am<\/span><\/span><span class="fr-guide-word-text">Fire/);
  assert.match(result.html, /fr-guide-chord">F<\/span><\/span><span class="fr-guide-word-text">light/);
  assert.match(result.html, /fr-guide-chord">G<\/span><\/span><span class="fr-guide-word-text">fades/);
});

test('renders standalone chord lines and numeric tab chord annotations as progressions', () => {
  const result = parse('Bars 1–2\nC G\n' + numericTab + '\n\n| [D] | [Em] |');
  assert.equal(result.hasLyrics, false);
  assert.equal(result.hasTab, true);
  assert.match(result.html, /fr-guide-progression/);
  assert.match(result.html, /fr-guide-divider/);
  assert.doesNotMatch(result.html, /e\|--/);
});

test('omits duplicate numeric-tab chord labels after a lyric guide', () => {
  const result = parse('C    G\nPlay softly\n\nC G\n' + numericTab);
  assert.equal(result.hasLyrics, true);
  assert.equal(result.hasTab, true);
  assert.equal(result.html.match(/fr-guide-chord">C</g).length, 1);
  assert.doesNotMatch(result.html, /fr-guide-progression/);
});

test('escapes literal markup in imported lyric text', () => {
  const result = parse('[C]<script>test</script>');
  assert.match(result.html, /&lt;script&gt;test&lt;\/script&gt;/);
  assert.doesNotMatch(result.html, /<script>/);
});
