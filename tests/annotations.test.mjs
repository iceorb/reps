import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {runInNewContext} from 'node:vm';
import test from 'node:test';

const window = {};
runInNewContext(readFileSync(new URL('../dist/annotations.js', import.meta.url), 'utf8'), {window});
const {resolveSection,forSection,valid,replace,remove,countBars} = window.RepsAnnotations;
const id = '30175780-bd83-4fd8-a40a-50edf377f59a';
const fixture = {id,sectionName:'Chorus',sectionIndex:2,bar:3,text:'Use a lighter touch here.'};
const part = name => ({name,text:'notation'});
const list = value => JSON.parse(JSON.stringify(value));

test('validates the shared optional annotation format including PDF and section-level notes', () => {
  assert.equal(valid(fixture),true);
  assert.equal(valid({...fixture,sectionName:'PDF',sectionIndex:0,bar:null}),true);
  const {bar,...sectionOnly} = fixture;
  assert.equal(valid(sectionOnly),true);
  for (const changes of [{id:'other'},{sectionIndex:-1},{sectionIndex:1.25},{bar:0},{bar:-1},{bar:2.5},{bar:'3'},{sectionName:''},{text:null}]) {
    assert.equal(Boolean(valid({...fixture,...changes})),false,JSON.stringify(changes));
  }
});

test('reconnects a note to its named section after reordering without moving it to an unrelated same-index section', () => {
  const parts = ['Intro','Chorus','Outro','Verse'].map(part);
  assert.equal(resolveSection(fixture,parts),1);
  assert.equal(resolveSection(fixture,['Intro','Verse','Outro'].map(part)),-1);
});

test('chooses the nearest matching occurrence of a duplicated section name, earlier on ties', () => {
  const parts=['Intro','Chorus','Verse','Chorus','Outro'].map(part);
  assert.equal(resolveSection(fixture,parts),1);
  assert.equal(resolveSection({...fixture,sectionIndex:3},parts),3);
  assert.equal(resolveSection({...fixture,sectionIndex:4},parts),3);
});

test('only shows resolved annotations in a section and keeps unmatched notes in the song-level data', () => {
  const note={...fixture,id:'a9175780-bd83-4fd8-a40a-50edf377f59a',sectionName:'Deleted section'};
  const song={annotations:[fixture,note],sections:['Intro','Chorus','Outro'].map(part)};
  assert.deepEqual(list(forSection(song,1)),[fixture]);
  assert.deepEqual(list(forSection(song,2)),[]);
  assert.deepEqual(song.annotations,[fixture,note]);
  assert.deepEqual(list(forSection({annotations:[{...fixture,sectionName:'PDF',sectionIndex:0}],type:'pdf',sections:[]},0)),[{...fixture,sectionName:'PDF',sectionIndex:0}]);
});

test('edits by UUID (case-insensitive across Swift and web backups) and does not mutate previous data', () => {
  const prior=[fixture];
  const item={...fixture,id:id.toUpperCase(),text:'New note',bar:undefined};
  assert.deepEqual(list(replace(prior,item)),list([item]));
  assert.deepEqual(prior,[fixture]);
  assert.deepEqual(list(remove(prior,id.toUpperCase())),[]);
  assert.deepEqual(list(replace(prior,{...fixture,id:'48175780-bd83-4fd8-a40a-50edf377f59a'})).length,2);
});

test('counts bars from score systems, including systems with only rests', () => {
  const fake={querySelectorAll(sel){
    assert.equal(sel,'.fr-tab-system');
    return [2,5,3].map(n=>({querySelectorAll(barSel){
      assert.equal(barSel,'.fr-tab-bars > .fr-tab-bar');return Array(n).fill({});
    }}));
  }};
  assert.equal(countBars(fake),7);
  assert.equal(countBars(null),0);
});

test('maps a painted, horizontally scrolled staff position to a section-relative bar', () => {
  const staff1={},staff2={};
  const system = (staff, positions) => ({
    contains(el){return el===staff;},
    querySelectorAll(){return positions.map(left=>({getBoundingClientRect(){return {left};}}));}
  });
  const fake={querySelectorAll(){return [system(staff1,[30,130,230]),system(staff2,[-40,90,220,350])];}};
  assert.equal(window.RepsAnnotations.barAtPoint(fake,staff1,95),1);
  assert.equal(window.RepsAnnotations.barAtPoint(fake,staff1,190),2);
  assert.equal(window.RepsAnnotations.barAtPoint(fake,staff2,30),3);
  assert.equal(window.RepsAnnotations.barAtPoint(fake,staff2,150),4);
  assert.equal(window.RepsAnnotations.barAtPoint(fake,staff2,300),5);
  assert.equal(window.RepsAnnotations.barAtPoint(fake,staff2,380),null);
});
