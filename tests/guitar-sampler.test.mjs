import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {runInNewContext} from 'node:vm';
import test from 'node:test';

const source = readFileSync(new URL('../dist/guitar-sampler.js', import.meta.url), 'utf8');
const library = JSON.parse(readFileSync(new URL('../dist/assets/guitar-library.json', import.meta.url), 'utf8'));

function rig() {
  const starts = [], requests = [], filters = [], failures = new Set();
  const fetch = async url => {
    requests.push(url);
    return {
      ok: !failures.has(url),
      json: async () => library,
      arrayBuffer: async () => new ArrayBuffer(1)
    };
  };
  const param = () => ({
    value: 0, setTargetAtTime() {}, setValueAtTime() {},
    linearRampToValueAtTime() {}, exponentialRampToValueAtTime() {}, cancelScheduledValues() {}
  });
  const node = () => ({connect() {}, disconnect() {}});
  const ctx = {
    currentTime: 0, sampleRate: 44100,
    createBuffer: (channels,length,sampleRate) => ({sampleRate,getChannelData:() => new Float32Array(length)}),
    createIIRFilter: (feedforward,feedback) => { filters.push({feedforward,feedback}); return node(); },
    createGain: () => ({...node(),gain:param()}),
    createBiquadFilter: () => ({...node(),gain:param(),frequency:param(),Q:param()}),
    createWaveShaper: node,
    createBufferSource: () => ({
      ...node(), playbackRate:param(),
      start(when,offset,length) { starts.push({when,offset,length,rate:this.playbackRate.value}); },
      stop() {}
    }),
    decodeAudioData: async () => ({duration:10000})
  };
  const window = {};
  runInNewContext(source,{window,fetch});
  return {sampler:new window.RepsGuitarSampler(ctx,node()), starts, failures, requests, filters};
}

test('nylon uses separate physical strings and alternate recorded takes for the same pitch', async () => {
  const {sampler,starts} = rig();
  assert.equal(await sampler.setTone('Fingerstyle'),false);
  const note = {string:0,pitch:64};
  sampler.strike({at:0,notes:[note]},0);
  sampler.strike({at:1,notes:[note]},1);
  sampler.strike({at:2,notes:[{string:1,pitch:64}]},2);
  const recorded = starts.map(hit => library.samples.find(s => s.bank==='fingerstyle' && s.start===hit.offset));
  assert.deepEqual(recorded.map(s=>s.string),[0,0,1]);
  assert.notEqual(recorded[0].take,recorded[1].take);
  for(let i=0;i<recorded.length;i++) {
    assert.ok(Math.abs(recorded[i].root + 12*Math.log2(starts[i].rate)-64)<1e-8);
    assert.equal(starts[i].when,i);
  }
});

test('pitched palm damping keeps the note and explicit X uses the recorded string mute', async () => {
  const {sampler,starts} = rig();
  await sampler.setTone('Fingerstyle');
  const pitch=45;
  sampler.strike({at:0,notes:[{string:5,pitch,palmMuted:true}]},0);
  sampler.strike({at:.25,notes:[{string:5,pitch:null}]},1);
  const samples = starts.map(hit=>library.samples.find(s=>s.bank==='fingerstyle' && s.start===hit.offset));
  assert.equal(samples[0].articulation,'sustain');
  assert.ok(Math.abs(samples[0].root+12*Math.log2(starts[0].rate)-pitch)<1e-8);
  assert.ok(starts[0].length/starts[0].rate <=.451);
  assert.equal(samples[1].articulation,'mute');
  assert.equal(samples[1].string,5);
});

test('Acoustic and Electric lead share only the released instrument and preserve its attacks', async () => {
  const {sampler,starts,requests,filters} = rig();
  const notes = [{string:2,pitch:55},{string:4,pitch:45,palmMuted:true},{string:5,pitch:null}];
  for (const tone of ['Acoustic','Electric lead']) {
    assert.equal(await sampler.setTone(tone), false);
    sampler.strike({at:.125,notes},1);
  }
  assert.deepEqual(requests,['assets/acoustic-guitar.mp3']);
  assert.deepEqual(starts.map(s => s.when),[1,1.008,1.016,1,1.008,1.016]);
  assert.deepEqual(starts.map(s => s.offset),[undefined,8,20,undefined,8.015,20.015]);
  assert.deepEqual(starts.map(s => s.length),[undefined,3.95,3.95,undefined,3.935,3.935]);
  assert.equal(starts[1].rate, 2 ** (-1/12));
  const pole = Math.exp(-2 * Math.PI * 2700 / 44100);
  assert.equal(filters.length,3);
  assert.ok(filters.every(f => f.feedforward[0]===1-pole && f.feedback[1]===-pole));
});

test('a failed nylon request falls back to the released fingerstyle and retries', async () => {
  const {sampler,starts,failures} = rig();
  failures.add('assets/'+library.banks.fingerstyle);
  assert.equal(await sampler.setTone('Fingerstyle'),true);
  sampler.strike({at:0,notes:[{string:2,pitch:55}]},0);
  assert.equal(starts[0].offset,20.015);
  failures.clear();
  assert.equal(await sampler.setTone('Fingerstyle'),false);
  sampler.strike({at:0,notes:[{string:2,pitch:55}]},1);
  assert.ok(library.samples.some(s=>s.bank==='fingerstyle'&&s.start===starts[1].offset));
});
