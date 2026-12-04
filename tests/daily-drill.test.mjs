import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import vm from 'node:vm';

const window = {};
vm.runInNewContext(fs.readFileSync(new URL('../dist/daily-drill.js', import.meta.url), 'utf8'), {window});
const {progress, songID, seconds} = window.DailyDrills;
const attempt = (id, level, steady, extra = {}) => ({id, songId: songID, seconds, endedAt: '2026-03-01T12:00:00Z', drill: {level, steady}, ...extra});

test('course checks belong to the lesson, survive later retries and exclude earlier drill history', () => {
  const history = [attempt('1', 0, true), attempt('2', 0, false), attempt('3', 1, true, {songId: 'older-song'}),
    attempt('4', 1, true, {seconds: 239}), attempt('5', 2, undefined)];
  assert.deepEqual([...progress(history, 0, 12).passed], [0]);
  assert.equal(progress(history.reverse(), 0, 12).latest.id, '2');
  assert.equal(progress(history, 1, 12).latest, undefined);
  assert.equal(progress(history, 2, 12).latest.id, '5');
});
