import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {runInNewContext} from 'node:vm';
import test from 'node:test';

const window = {};
for (const script of ['fingerings', 'playback']) {
  runInNewContext(readFileSync(new URL('../dist/' + script + '.js', import.meta.url), 'utf8'), {window});
}

test('open C tab labels, open-string pitches and capo agree', () => {
  const source = ['e','C','G','C','G','C'].map(label => label + '|--0--|').join('\n');
  const system = {
    querySelectorAll: () => [],
    querySelector: () => ({textContent: source})
  };
  const staff = {querySelectorAll: selector => selector === '.fr-tab-system' ? [system] : []};
  for (const tuning of ['Open C', 'Open C (CGCGCE)', 'C G C G C E']) {
    const score = window.TabPlayback.readScore({type:'text', tuning, capo:2}, staff);
    assert.deepEqual(Array.from(score.events[0].notes, note => note.pitch), [66,62,57,50,45,38]);
  }
  assert.ok(window.TabPlayback.readScore({type:'text', tuning:'Standard', capo:2}, staff).reason);
});

test('johnMP chord diagrams label retuned strings and use the score voicings', () => {
  const score = {querySelectorAll: () => ['C','G','Am','C/F','Em'].map(textContent => ({textContent}))};
  const target = {};
  window.Fingerings.show(target, score, {tuning:'Open C', capo:2});
  assert.equal(target.hidden, false);
  assert.match(target.innerHTML, /C: C open, G open, C open, G open, C open, e open/);
  assert.match(target.innerHTML, /G: C muted, G open, C fret 2 finger 1, G fret 4 finger 3, C muted, e muted/);
  assert.match(target.innerHTML, /Am: C muted, G fret 2 finger 1, C fret 4 finger 3, G muted, C open, e open/);
  assert.match(target.innerHTML, /C\/F: C fret 5 finger 1, G muted, C open, G open, C open, e open/);
  assert.doesNotMatch(target.innerHTML, /<figcaption>Em/);
  assert.match(target.innerHTML, /Frets from capo 2/);
});
