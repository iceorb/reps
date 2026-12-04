import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import vm from 'node:vm';

const window = {};
vm.runInNewContext(fs.readFileSync(new URL('../dist/daily-drill.js', import.meta.url), 'utf8'), {window});
const {progress} = window.DailyDrills;
const day = n => new Date(2026, 2, n, 12);
function attempt(d, steady, level = 1, seconds = 240) {
  return {id: String(d), endedAt: day(d).toISOString(), seconds, drill: {level, steady}};
}
test('daily progression counts one completed check-in per date and preserves missed days', () => {
  const first = attempt(1, true);
  const plan = progress([first, first, attempt(2, true, 1, 20), attempt(6, true)], 6, day(7));
  assert.equal(plan.level, 2);
  assert.equal(plan.today, undefined);
});
test('a rough day at a chosen starting skill repeats it and the final skill stays in range', () => {
  const history = [attempt(1, true, 5), attempt(2, false, 5), attempt(3, true, 5)];
  assert.equal(progress(history, 6, day(3)).cleanDays, 1);
  history.push(attempt(4, true, 5));
  const plan = progress(history, 6, day(4));
  assert.equal(plan.level, 5);
  assert.equal(plan.cleanDays, 0);
  assert.equal(plan.today.id, '4');
});
