import {readFileSync} from 'node:fs';
import {runInNewContext} from 'node:vm';
import test from 'node:test';
import assert from 'node:assert/strict';

const source = readFileSync(new URL('../dist/smart-practice.js', import.meta.url),'utf8');

function rig() {
  let now = new Date(2026, 11, 5, 9).getTime(), local = false, backing = false, manual;
  const intervals = new Map(), storage = new Map(), sessions = new Map();
  const element = () => ({textContent:'', dataset:{}, setAttribute() {}, querySelector() { return element(); }});
  const label = element(), clock = element(), display = element();
  display.querySelector = selector => selector === 'time' ? clock : label;
  const doc = {hidden:false, getElementById:() => display, addEventListener(){}, removeEventListener(){}};
  const window = {addEventListener(){}, removeEventListener(){},
    TabPlayback:{isPlaying:() => local,isLooping:() => false},
    BackingVideo:{isPlaying:() => backing},
    PracticeTools:{manualSnapshot:() => ({pending:[],row:manual,running:!!manual})}};
  class Clock extends Date {
    constructor(...args) { super(...(args.length ? args : [now])); }
    static now() { return now; }
  }
  runInNewContext(source, {window,document:doc, Date:Clock,
    localStorage:{getItem:key => storage.get(key),setItem:(k,v) => storage.set(k,v)},
    setInterval:(fn,ms) => {intervals.set(ms,fn);return ms;}, clearInterval:id => intervals.delete(id)
  });
  const api = window.SmartPractice;
  const close = api.mount(element(),{song:{id:'song',title:'Song'},manual:() => !!manual,clickTime:() => -Infinity,
    save:async row => {sessions.set(row.id,{...row});api.setSessions([...sessions.values()]);}});
  async function advance(seconds) {
    for(let i=0;i<seconds*4;i++) {
      now+=250;
      intervals.get(250)?.();
      if (i%4===3) intervals.get(1000)?.();
      await Promise.resolve();
    }
  }
  return {api,label,clock,close,advance,sessions,
    play:v=>local=v, backing:v=>backing=v, manual:v=>manual=v, date:()=>new Date(now).toISOString()};
}

test('the persistent clock freezes during a gap, credits it on resumption, and merges saved rows once', async () => {
  const x = rig();
  const history = {id:'earlier',seconds:60,endedAt:x.date()};
  x.sessions.set(history.id,history);x.api.setSessions([history]);
  await x.advance(3);assert.equal(x.clock.textContent,'1:00');assert.equal(x.label.textContent,'Ready');
  x.play(true);await x.advance(4);assert.equal(x.clock.textContent,'1:03');assert.equal(x.label.textContent,'Counting');
  x.play(false);await x.advance(15);assert.equal(x.label.textContent,'Holding');assert.equal(x.clock.textContent,'1:03');
  x.play(true);await x.advance(2);assert.equal(x.clock.textContent,'1:20');
  x.close();await x.advance(5);assert.equal(x.label.textContent,'Ready');assert.equal(x.clock.textContent,'1:20');
  assert.equal([...x.sessions.values()].reduce((sum,row)=>sum+row.seconds,0),80);
});

test('a backing track or manual timer ends the smart span without backfilling that time', async () => {
  const x = rig();x.play(true);await x.advance(3);
  x.play(false);x.backing(true);await x.advance(12);assert.equal(x.label.textContent,'Paused');assert.equal(x.clock.textContent,'0:02');
  x.backing(false);x.play(true);await x.advance(3);assert.equal(x.clock.textContent,'0:04');
  x.manual({id:'manual',seconds:7,endedAt:x.date()});await x.advance(8);
  assert.equal(x.label.textContent,'Manual');assert.equal(x.clock.textContent,'0:11');
  x.manual(null);await x.advance(2);assert.equal(x.clock.textContent,'0:05');
});
