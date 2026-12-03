// Practice annotations live on the song record, not in the imported notation.
(() => {
  'use strict';
  const controllers = new Set();
  const queues = new Map();
  const uuidPattern = /^[\da-f]{8}-[\da-f]{4}-[\da-f]{4}-[\da-f]{4}-[\da-f]{12}$/i;
  const positive = value => Number.isSafeInteger(value) && value > 0;
  const valid = note => note && typeof note === 'object' &&
    typeof note.id === 'string' && uuidPattern.test(note.id) &&
    typeof note.sectionName === 'string' && !!note.sectionName.trim() &&
    Number.isSafeInteger(note.sectionIndex) && note.sectionIndex >= 0 &&
    (note.bar == null || positive(note.bar)) && typeof note.text === 'string';
  const notes = song => (Array.isArray(song.annotations) ? song.annotations : []).filter(valid);
  const sections = song => Array.isArray(song.sections) && song.sections.length ? song.sections :
    song.type === 'pdf' ? [{name:'PDF'}] : [];
  const sectionName = section => typeof section === 'string' ? section : section?.name || 'Tab';
  const canonicalId = id => id.toLowerCase();

  function resolveSection(note, parts) {
    let best = -1, distance = Infinity;
    parts.forEach((part, i) => {
      if (sectionName(part) !== note.sectionName) return;
      const delta = Math.abs(i - note.sectionIndex);
      if (delta < distance) {best = i; distance = delta;}
    });
    return best;
  }
  function forSection(song, sectionIndex) {
    const parts = sections(song);
    return notes(song).filter(note => resolveSection(note, parts) === sectionIndex);
  }
  function replace(list, item) {
    const id = canonicalId(item.id);
    const index = list.findIndex(note => canonicalId(note.id) === id);
    if (index < 0) return [...list, item];
    return list.map((note, i) => i === index ? item : note);
  }
  function remove(list, id) {
    return list.filter(note => canonicalId(note.id) !== canonicalId(id));
  }
  function newID() {
    if (globalThis.crypto?.randomUUID) return globalThis.crypto.randomUUID();
    const bytes = new Uint8Array(16);
    if (globalThis.crypto?.getRandomValues) globalThis.crypto.getRandomValues(bytes);
    else bytes.forEach((_, i) => {bytes[i] = Math.floor(Math.random()*256);});
    bytes[6] = (bytes[6] & 15) | 64; bytes[8] = (bytes[8] & 63) | 128;
    const hex = [...bytes].map(b => b.toString(16).padStart(2,'0')).join('');
    return [hex.slice(0,8),hex.slice(8,12),hex.slice(12,16),hex.slice(16,20),hex.slice(20)].join('-');
  }
  function commit(song, mutate, onChange) {
    // Serialize across both the note list and section editors. Read the latest in-memory
    // annotation list only after prior writes finish so rapid edits do not lose notes.
    const previous = queues.get(song.id) || Promise.resolve();
    const task = previous.catch(() => {}).then(async () => {
      const list = mutate(notes(song));
      if (onChange) await onChange(list);
      else {
        const saved = await window.FretStore.saveSong({id:song.id, annotations:list});
        if (saved?.updatedAt) song.updatedAt = saved.updatedAt;
      }
      song.annotations = list;
      for (const controller of controllers) {
        if (controller.song.id !== song.id) continue;
        controller.song.annotations = list;
        controller.refresh();
      }
    });
    queues.set(song.id, task);
    const clear = () => {if (queues.get(song.id) === task) queues.delete(song.id);};
    task.then(clear,clear);
    return task;
  }

  function node(tag, className, content) {
    const el = document.createElement(tag);
    if (className) el.className = className;
    if (content !== undefined) el.textContent = content;
    return el;
  }
  function button(label, className, title) {
    const el = node('button',className,label);
    el.type = 'button';
    if (title) el.setAttribute('aria-label',title);
    return el;
  }
  function icon(name) {
    const el = node('span','ann-icon');
    el.setAttribute('aria-hidden','true');
    if (window.FRIcon) el.innerHTML = window.FRIcon(name);
    return el;
  }
  function barSystems(element) {
    return [...(element?.querySelectorAll('.fr-tab-system') || [])].map(el => ({
      el, count:Math.max(0,el.querySelectorAll('.fr-tab-bars > .fr-tab-bar').length - 1)
    }));
  }
  function countBars(element) {
    return barSystems(element).reduce((sum, entry) => sum + entry.count, 0);
  }
  function reduceMotion() {
    return typeof matchMedia==='function' && matchMedia('(prefers-reduced-motion: reduce)').matches;
  }
  // Positions use the painted bar boundaries, not container width, so a horizontally
  // scrolled long system still maps a touch to the right local measure.
  function barAtPoint(element, staff, x) {
    let offset=0;
    for (const item of barSystems(element)) {
      if (item.el.contains(staff)) {
        const edges=[...item.el.querySelectorAll('.fr-tab-bars > .fr-tab-bar')].map(bar=>bar.getBoundingClientRect().left);
        if (!edges.length || x<edges[0] || x>edges.at(-1)) return null;
        for (let i=1;i<edges.length;i++) if (x<=edges[i]) return offset+i;
        return null;
      }
      offset+=item.count;
    }
    return null;
  }
  function gotoBar(element, bar) {
    for (const item of barSystems(element)) {
      if (bar <= item.count) {
        const voice=item.el.querySelector('.fr-tab-voices');
        const edges=[...item.el.querySelectorAll('.fr-tab-bars > .fr-tab-bar')];
        const left=edges[bar-1]?.getBoundingClientRect().left;
        const right=edges[bar]?.getBoundingClientRect().left;
        if (voice && Number.isFinite(left) && Number.isFinite(right)) {
          const bounds=voice.getBoundingClientRect();
          const marker=node('span','ann-bar-highlight');
          marker.style.left=(left-bounds.left)+'px';
          marker.style.width=(right-left)+'px';
          marker.setAttribute('aria-hidden','true');
          for (const prior of voice.querySelectorAll('.ann-bar-highlight')) prior.remove();
          voice.append(marker);
          marker.scrollIntoView({block:'nearest',inline:'center',behavior:reduceMotion()?'auto':'smooth'});
          setTimeout(()=>marker.remove(),1600);
        } else item.el.scrollIntoView({block:'nearest',behavior:reduceMotion()?'auto':'smooth'});
        return true;
      }
      bar -= item.count;
    }
    return false;
  }

  function mount(container, options) {
    return mountPanel(container,options,false);
  }
  function mountSongNotes(container, options) {
    return mountPanel(container,options,true);
  }
  function mountPanel(container, options, all) {
    if (!container) return {destroy(){},refresh(){}};
    // A replaced score may re-use a container. Do not keep stale listeners/controllers.
    for (const controller of controllers) if (controller.container === container) controller.destroy();
    const {song,sectionIndex,getCurrentBar,scoreElement,onChange,jumpToBar} = options;
    const partName = sectionName(options.section ?? sections(song)[sectionIndex]);
    const knownCount = Number.isSafeInteger(options.barCount) && options.barCount > 0 ? options.barCount : countBars(scoreElement);
    let editing = null, draft = null, busy = false, destroyed = false;
    const panel = node('section',all?'ann-panel ann-summary':'ann-panel ann-section');
    panel.setAttribute('aria-label', all?'Score annotations':partName+' practice annotations');
    const header = node('div','ann-heading');
    const title = node(all?'h3':'div','ann-title');
    title.append(icon('note'),node('span',null,all?'Score annotations':'Section notes'));
    const count = node('span','ann-count');
    count.setAttribute('aria-live','polite');
    title.append(count);
    const add = button('+ Add note','ann-add',all?'Add a score annotation':'Add a note to '+partName);
    header.append(title,add);
    const list = node('ul','ann-list');
    const editor = node('div','ann-editor-slot');
    const status = node('p','ann-status');
    status.setAttribute('role','status');
    panel.append(header,list,editor,status);
    container.replaceChildren(panel);

    const controlsFor = index => [...controllers].find(c =>
      c.song.id===song.id && !c.all && c.sectionIndex===index);
    const barCountFor = index => (!all && index===sectionIndex) ? knownCount : controlsFor(index)?.barCount || 0;
    const showDraft = () => {
      draft?.scrollIntoView({block:'nearest',behavior:reduceMotion()?'auto':'smooth'});
    };
    const openEditor = (note=null, prefill=null) => {
      if (busy) return;
      if (draft) {status.textContent='Finish or cancel your current note first.';showDraft();return;}
      editing = note;
      status.textContent = '';
      editor.replaceChildren();
      const form = node('form','ann-form');
      form.setAttribute('aria-label',note?'Edit practice annotation':'New practice annotation');
      const heading = node('div','ann-form-head',note?'Edit note':'New note');
      const target = node('div','ann-target-fields');
      let resolved = note ? resolveSection(note,sections(song)) : all ? 0 : sectionIndex;
      if (resolved < 0 && !all) resolved = sectionIndex;
      const sectionField = node('label','ann-field');
      sectionField.append(node('span',null,'Section'));
      const sectionSelect = node('select','ann-select');
      if (all) {
        if (note && resolved < 0) {
          const option = node('option',null,note.sectionName+' (original section unavailable)');
          option.value = '-1'; sectionSelect.append(option);
        }
        sections(song).forEach((part,i) => {
          const option = node('option',null,sectionName(part));
          option.value=String(i);
          sectionSelect.append(option);
        });
        sectionSelect.value=String(resolved);
        sectionField.append(sectionSelect);
        target.append(sectionField);
      }
      const anchorLabel = node('label','ann-field');
      anchorLabel.append(node('span',null,'Location'));
      const anchor = node('select','ann-select');
      for (const [value,label] of [['section','Entire section'],['bar','Specific bar']]) {
        const option = node('option',null,label);
        option.value=value;
        anchor.append(option);
      }
      const rawCurrent = positive(prefill) ? prefill : !all && typeof getCurrentBar === 'function' ? getCurrentBar() : null;
      const current = positive(rawCurrent) && (!knownCount || rawCurrent <= knownCount) ? rawCurrent : null;
      anchor.value=(note ? positive(note.bar) : current !== null) ? 'bar':'section';
      anchorLabel.append(anchor);
      const barLabel = node('label','ann-field ann-bar-field');
      barLabel.append(node('span',null,'Bar number'));
      const bar = node('input','ann-bar');
      bar.type='number';bar.min='1';bar.step='1';
      bar.value=String(note?.bar || current || 1);
      barLabel.append(bar);
      const updateBar = () => {
        const selected = all?Number(sectionSelect.value):sectionIndex;
        const limit=barCountFor(selected);
        barLabel.hidden=anchor.value!=='bar';
        bar.disabled=barLabel.hidden;
        bar.required=!barLabel.hidden;
        // Preserve a historic out-of-range anchor until the user chooses a new location.
        const retainOriginal=note?.bar && resolved===selected ? note.bar : 0;
        if (limit) bar.max=String(Math.max(limit,retainOriginal));else bar.removeAttribute('max');
        bar.title=limit?'Choose a bar from 1 to '+limit:'Enter the printed bar number';
      };
      anchor.onchange=updateBar;
      sectionSelect.onchange=()=>{bar.value='1';updateBar();};
      updateBar();
      target.append(anchorLabel,barLabel);
      const bodyLabel = node('label','ann-field');
      bodyLabel.append(node('span',null,'Practice note'));
      const body = node('textarea','ann-textarea');
      body.rows=3;body.required=true;
      body.placeholder='e.g. Slow down here, relax the fretting hand…';
      body.value=note?.text || '';
      bodyLabel.append(body);
      const actions=node('div','ann-form-actions');
      const cancel=button('Cancel','ann-secondary');
      const save=button('Save note','ann-primary');save.type='submit';
      const error=node('p','ann-error');
      error.setAttribute('role','alert');
      actions.append(cancel,save);
      form.append(heading,target,bodyLabel,error,actions);
      editor.append(form);draft=form;add.disabled=true;
      cancel.onclick=closeEditor;
      form.onsubmit=async event=>{
        event.preventDefault();
        if (busy) return;
        const text=body.value.trim();
        if (!text) {error.textContent='Enter a note before saving.';body.focus();return;}
        const selected=all?Number(sectionSelect.value):sectionIndex;
        const selectedPart=sections(song)[selected];
        if (!selectedPart && !(note && selected<0)) {error.textContent='Select a section.';return;}
        const value=Number(bar.value);
        const span=anchor.value==='bar';
        const max=bar.max?Number(bar.max):Infinity;
        if (span && (!positive(value)||value>max)) {error.textContent='Enter a valid bar number.';bar.focus();return;}
        const item={
          id:note?.id || newID(),
          sectionName: selectedPart?sectionName(selectedPart):note.sectionName,
          sectionIndex: selectedPart?selected:note.sectionIndex,
          ...(span?{bar:value}:{}),
          text
        };
        busy=true;save.disabled=true;cancel.disabled=true;save.textContent='Saving…';
        error.textContent='';
        try {
          await commit(song,list=>replace(list,item),onChange);
          if (!destroyed) {busy=false;closeEditor();status.textContent='Note saved.';}
        } catch {
          if (!destroyed) {error.textContent='Could not save this note. Please try again.';busy=false;save.disabled=false;cancel.disabled=false;save.textContent='Save note';}
        }
      };
      requestAnimationFrame(()=>{if (!destroyed && draft===form) {
        if (positive(prefill)) showDraft();
        body.focus({preventScroll:true});
      }});
    };
    const closeEditor = () => {
      draft=null;editing=null;editor.replaceChildren();add.disabled=false;
      add.focus({preventScroll:true});
    };

    const refresh = () => {
      if (destroyed) return;
      const parts=sections(song);
      const items=all?notes(song):forSection(song,sectionIndex);
      items.sort((a,b)=> {
        if (all) {
          const ai=resolveSection(a,parts),bi=resolveSection(b,parts);
          if (ai!==bi) return (ai<0?Infinity:ai)-(bi<0?Infinity:bi);
        }
        return (a.bar||0)-(b.bar||0);
      });
      count.textContent=String(items.length);
      list.replaceChildren();
      list.hidden=!items.length;
      for (const note of items) {
        const li=node('li','ann-item');
        const copy=node('div','ann-copy');
        const location=node('div','ann-location');
        const index=resolveSection(note,parts);
        if (all) location.append(node('span','ann-section-label',note.sectionName+(index<0?' · Unavailable':'')));
        if (note.bar) {
          const targetControl=all?controlsFor(index):null;
          const callback=all?targetControl?.jump:jumpToBar || (scoreElement? n=>gotoBar(scoreElement,n):null);
          const targetCount=all?targetControl?.barCount:knownCount;
          if (callback && targetCount>=note.bar) {
            const tag=button('Bar '+note.bar,'ann-anchor','Go to bar '+note.bar+' in '+note.sectionName);
            tag.onclick=()=>callback(note.bar);
            location.append(tag);
          } else location.append(node('span','ann-anchor','Bar '+note.bar));
        } else location.append(node('span','ann-anchor','Whole section'));
        const text=node('p','ann-body',note.text);
        copy.append(location,text);
        const actions=node('div','ann-item-actions');
        const edit=button('','ann-icon-btn','Edit note: '+note.text.slice(0,80));
        edit.title='Edit note';edit.append(icon('edit'));
        edit.onclick=()=>openEditor(note);
        const del=button('','ann-icon-btn','Delete note: '+note.text.slice(0,80));
        del.title='Delete note';del.append(icon('close'));
        del.onclick=()=>{
          if (busy) return;
          actions.replaceChildren();
          const prompt=node('span','ann-delete-prompt','Delete?');
          const cancel=button('Keep','ann-secondary');
          const confirm=button('Delete','ann-danger');
          cancel.onclick=()=>refresh();
          confirm.onclick=async()=>{
            if (busy) return;
            busy=true;confirm.disabled=true;cancel.disabled=true;
            try {
              await commit(song,list=>remove(list,note.id),onChange);
              if (!destroyed) {
                busy=false;if (editing && canonicalId(editing.id)===canonicalId(note.id)) closeEditor();
                status.textContent='Note deleted.';
              }
            } catch {
              if (!destroyed) {busy=false;cancel.disabled=false;confirm.disabled=false;status.textContent='Could not delete this note. Try again.';}
            }
          };
          actions.append(prompt,cancel,confirm);
          cancel.focus({preventScroll:true});
        };
        actions.append(edit,del);
        li.append(copy,actions);
        list.append(li);
      }
    };
    let press=null;
    const scoreScroller=scoreElement?.closest('#score');
    const pointerDown=event=>{
      if (event.button!==0 || event.target.closest('button,a,input,select,textarea,[role=button]')) {press=null;return;}
      const staff=event.target.closest('.fr-tab-staff');
      if (!staff || !scoreElement.contains(staff)) {press=null;return;}
      const system=staff.closest('.fr-tab-system');
      press={staff,system,x:event.clientX,y:event.clientY,scroll:system.scrollLeft,
        scoreScroll:scoreScroller?.scrollTop,windowScroll:window.scrollY};
    };
    const pointerMove=event=>{
      if (press && Math.hypot(event.clientX-press.x,event.clientY-press.y)>10) press=null;
    };
    const pointerCancel=()=>{press=null;};
    const staffClick=event=>{
      const initial=press;press=null;
      if (!initial || busy || event.defaultPrevented ||
          event.target.closest('button,a,input,select,textarea,[role=button]') ||
          event.target.closest('.fr-tab-staff')!==initial.staff ||
          Math.hypot(event.clientX-initial.x,event.clientY-initial.y)>10 ||
          Math.abs(initial.system.scrollLeft-initial.scroll)>3 ||
          Math.abs((scoreScroller?.scrollTop||0)-(initial.scoreScroll||0))>3 ||
          Math.abs(window.scrollY-initial.windowScroll)>3) return;
      const bar=barAtPoint(scoreElement,initial.staff,event.clientX);
      if (positive(bar)) openEditor(null,bar);
    };
    if (scoreElement && knownCount) {
      scoreElement.classList.add('ann-tappable');
      for (const staff of scoreElement.querySelectorAll('.fr-tab-staff')) staff.title='Click or tap a bar to add a note';
      scoreElement.addEventListener('pointerdown',pointerDown);
      scoreElement.addEventListener('pointermove',pointerMove);
      scoreElement.addEventListener('pointercancel',pointerCancel);
      scoreElement.addEventListener('click',staffClick);
      const tip=node('p','ann-tip','Tap any bar in Original tab to add a note there.');
      header.after(tip);
    }
    const controller={
      container,song,sectionIndex,all,barCount:knownCount,refresh,
      jump:jumpToBar || (scoreElement?bar=>gotoBar(scoreElement,bar):null),
      destroy(){
        destroyed=true;controllers.delete(controller);
        if (scoreElement && knownCount) {
          scoreElement.classList.remove('ann-tappable');
          scoreElement.removeEventListener('pointerdown',pointerDown);
          scoreElement.removeEventListener('pointermove',pointerMove);
          scoreElement.removeEventListener('pointercancel',pointerCancel);
          scoreElement.removeEventListener('click',staffClick);
        }
        if (panel.parentNode===container) container.replaceChildren();
      }
    };
    add.onclick=()=>openEditor();
    if (all && !sections(song).length) add.disabled=true;
    controllers.add(controller);
    refresh();
    // Song-level badges may initially render before their section controllers.
    if (!all) for (const c of controllers) if (c.all && c.song.id===song.id) c.refresh();
    return controller;
  }
  function unmountAll(){ for(const controller of [...controllers]) controller.destroy(); }
  window.RepsAnnotations=Object.freeze({mount,mountSongNotes,unmountAll,resolveSection,forSection,valid,replace,remove,countBars,gotoBar,barAtPoint});
})();
