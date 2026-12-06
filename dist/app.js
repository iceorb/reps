(() => {
  'use strict';
  const $ = id => document.getElementById(id);
  const icon = window.FRIcon;
  const escape = value => String(value ?? '').replace(/[&<>"']/g, char => ({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[char]));
  const read = (key, fallback) => {try {return localStorage.getItem('fr.' + key) || fallback;} catch {return fallback;}};
  const write = (key, value) => {try {localStorage.setItem('fr.' + key, value);} catch {}};
  const labels = {practice:'Practice room', library:'Song library', log:'Your practice'};
  const route = () => Object.hasOwn(labels, location.hash.slice(1)) ? location.hash.slice(1) : 'log';
  let songs = [], sessions = [], selectedId = read('selected', ''), ready = false;
  let requestedCase, world;
  let goal = Math.max(1, Math.min(480, Number(read('daily-goal',30)) || 30));
  let pdfUrl, toastTimer, stopTrackingScore, noteVersion = 0;
  const current = () => songs.find(song => song.id === selectedId);
  const pinned = song => song.pinned ?? (song.id === 'ive-seen-it-olivia-dean');
  function notify(message) {
    $('toast').textContent = message;
    $('toast').classList.add('visible');
    clearTimeout(toastTimer);
    toastTimer = setTimeout(() => $('toast').classList.remove('visible'),3400);
  }
  function renderGoal() {
    SmartPractice.setSessions(sessions);
    const today = new Date().toDateString();
    const seconds = sessions.reduce((total, entry) => total + (new Date(entry.endedAt).toDateString() === today ? entry.seconds : 0),0);
    $('today-minutes').textContent = Math.floor(seconds / 60);
    $('goal-minutes').textContent = goal;
    $('goal-progress').style.width = Math.min(100,seconds / (goal * 60) * 100) + '%';
  }
  const freePractice = {id:'general-practice',title:'Free practice',bpm:90,meter:'4/4'};
  function tile(song, index) {
    const cover=window.FretArtwork[song.id];
    if(cover)return '<span class="art-tile"><img alt="" src="'+escape(cover.src)+'"></span>';
    return '<span class="art-tile '+(index%2?'forest':'sunset')+'" aria-hidden="true"></span>';
  }
  function renderSidebar() {
    $('library-count').textContent = songs.length;
    const pins = songs.filter(pinned);
    $('pinned-songs').innerHTML = pins.map((song, i) => '<button class="pin-item' + (song.id === selectedId ? ' selected' : '') + '" data-song="' + escape(song.id) + '">'+tile(song,i)+'<span>'+escape(song.title)+'</span></button>').join('') || '<p class="no-pins">Pin songs from your library.</p>';
    renderGoal();
  }
  async function update(id, patch) {
    const song = songs.find(item => item.id === id);
    if (!song) return;
    await FretStore.saveSong({id,...patch});
    Object.assign(song,patch);
  }
  function switchRoute(page) {
    if (route() !== page) location.hash = page;
    else renderPage();
  }
  function showShelf(id) {
    requestedCase=id;
    switchRoute('library');
    window.scrollTo(0,0);
  }
  function selectSong(id) {
    if (!songs.some(song => song.id === id)) return;
    selectedId = id;
    write('selected',id);
    switchRoute('practice');
    window.scrollTo(0,0);
  }
  async function togglePin(id) {
    const song = songs.find(item => item.id === id);
    if (!song) return;
    try {
      await update(id,{pinned:!pinned(song)});
      renderSidebar();
      renderWorld(id);
    } catch {notify('Could not save the pin. Try again.');}
  }
  function openImport() {
    if (!ready) return;
    ImportDialog.open({notify,onImport:async saved => {
      songs = await FretStore.listSongs();
      selectSong(saved.id);
      notify('Tab added to your library.');
    }});
  }
  async function onSession(entry) {
    await FretStore.recordSession(entry);
    sessions = await FretStore.listSessions();
    renderGoal();
    PracticeTools.refresh();
    if (route() === 'log') renderSecondary();
  }
  function clearReader() {
    TabPlayback.unmount();
    RepsAnnotations.unmountAll();
    $('phrase-jump').onchange = null;
    $('sounding-phrase').onclick = null;
    $('sounding-phrase').hidden = true;
    stopTrackingScore?.();
    stopTrackingScore = null;
    if (pdfUrl) {URL.revokeObjectURL(pdfUrl);pdfUrl = null;}
  }
  function drawScore(song) {
    clearReader();
    const sections = song.sections || [];
    const index = Math.max(0,Math.min(sections.length-1,Number(song.lastSection) || 0));
    $('phrase-jump').replaceChildren(...sections.map((item,i) => new Option(item.name, String(i), false, i === index)));
    $('section-list').hidden = song.type === 'pdf' || !sections.length;
    $('section-heading').textContent = song.type === 'pdf' ? 'PDF tab' : sections[index]?.name || 'Tab';
    $('section-counter').textContent = song.type === 'pdf' ? '' : 'Section '+String(index+1).padStart(2,'0')+' / '+String(sections.length).padStart(2,'0');
    $('reader-transport').replaceChildren();
    $('reader-options').hidden = true;
    $('chord-fingerings').hidden = true;
    const track = {
      'ive-seen-it-olivia-dean':'1817609516',
      'seasons-wave-to-earth':'1781856632',
      'about-you-the-1975':'1850019038',
      'about-you-easy':'1850019038',
      'about-you-johnmp':'1850019038',
      'kilby-girl-the-backseat-lovers':'1517139762',
      'hey-jude-the-beatles':'1440834224',
      'hey-jude-beginner':'1440834224',
      'watchtower-jimi-hendrix':'357653191'
    }[song.id];
    $('arrangement-info').hidden = !track;
    const adaptation = ['hey-jude-the-beatles','seasons-wave-to-earth','watchtower-jimi-hendrix'].includes(song.id);
    $('arrangement-info').innerHTML = track ? (adaptation ? 'Simplified guitar accompaniment ' : '') + '<a target="_blank" rel="noopener" href="https://music.apple.com/us/song/'+track+'">Hear the recording</a>' : '';
    const referencePDF = TabReader.referencePDF?.(song);
    const tutorial = TabReader.tutorialURL(song);
    const lessonLink = $('reader-tutorial');
    lessonLink.hidden = !tutorial;
    if (tutorial) lessonLink.href = tutorial;
    else lessonLink.removeAttribute('href');
    const referenceLink = $('reader-reference-pdf');
    referenceLink.hidden = !referencePDF;
    const pdfLabels = {
      'about-you-the-1975': 'Video tab screenshots ↗',
      'about-you-easy': 'Easy practice sheet ↗'
    };
    referenceLink.textContent = DailyDrills.isCourse(song.id) ? 'Carcassi method booklet ↗' : (pdfLabels[song.id] ?? 'Original PDF ↗');
    if (referencePDF) referenceLink.href = referencePDF;
    else referenceLink.removeAttribute('href');
    if (song.type === 'pdf' && song.file instanceof Blob) {
      pdfUrl = URL.createObjectURL(song.file);
      $('score').innerHTML = '<a class="pdf-link" target="_blank" rel="noopener" href="'+pdfUrl+'">Open full PDF</a><iframe class="pdf-viewer" title="PDF tab" src="'+pdfUrl+'"></iframe>';
    } else {
      continuousScore(song, Boolean(referencePDF || tutorial));
    }
    RepsAnnotations.mountSongNotes($('song-annotations'), {song});
  }
  function continuousScore(song, hasReference) {
    const score = $('score');
    const toggle = $('reader-options').querySelector('.reader-mode');
    let mode = read('reader-mode.' + song.id, 'guide');
    let selected = -1, startIndex = -1, sounding = -1, browsingDuringPlay = false;
    function showSounding() {
      const button = $('sounding-phrase');
      button.hidden = sounding < 0;
      if (!button.hidden) {
        const following = sounding === selected;
        button.textContent = following ? 'Playing' : 'Playing · ' + song.sections[sounding].name + ' ↗';
        button.title = 'Jump to the playing phrase';
        button.setAttribute('aria-label', 'Jump to playing phrase, ' + song.sections[sounding].name);
      }
    }
    score.replaceChildren();
    const sheets = song.sections.map((section, index) => {
      const guide = DailyDrills.isCourse(song.id) ? null : ChordReader.render(song, index);
      const page = document.createElement('section');
      page.className = 'score-section';
      page.innerHTML = '<header class="score-section-heading"><h3><button class="select-section" type="button"><small></small><span></span></button></h3></header>' +
        '<div class="section-guide"></div><div class="section-staff"></div><div class="section-annotations"></div>';
      const heading = page.querySelector('.select-section span');
      heading.textContent = section.name;
      page.querySelector('small').textContent = 'Section ' + (index + 1) + ' / ' + song.sections.length;
      const staff = page.querySelector('.section-staff');
      const chords = page.querySelector('.section-guide');
      staff.innerHTML = TabReader.render(song, index);
      if (guide) chords.innerHTML = guide.html;
      if (guide?.independent) {
        const hint = document.createElement('p');
        hint.className = 'reader-hint';
        hint.textContent = 'Playback follows the original fingerpicked tab.';
        chords.prepend(hint);
      }
      if ([...staff.querySelectorAll('.fr-tab-fret')].some(note => /^[xX]$/.test(note.textContent))) {
        const hint = document.createElement('p');
        hint.className = 'reader-hint';
        hint.textContent = 'X = muted hit. Rest a finger lightly on the string, then strike it.';
        staff.prepend(hint);
      }
      score.append(page);
      const playable = TabPlayback.readScore(song, staff, section.text);
      const button = page.querySelector('.select-section');
      button.setAttribute('aria-label', 'Select ' + section.name);
      button.onclick = () => select(index, true);
      RepsAnnotations.mount(page.querySelector('.section-annotations'), {song, section, sectionIndex: index, scoreElement: staff,
        getCurrentBar: () => selected === index ? TabPlayback.currentBar() : null,
        jumpToBar: bar => {
          mode = 'original';
          write('reader-mode.' + song.id, mode);
          applyMode();
          RepsAnnotations.gotoBar(staff, bar);
        }});

      return {page, chords, staff, guide, playable, button};
    });
    const hasGuide = sheets.some(sheet => sheet.guide);
    $('reader-options').hidden = !hasGuide && !hasReference;
    toggle.hidden = !hasGuide;
    toggle.querySelector('[data-reader-mode="guide"]').textContent = sheets.some(s => s.guide?.hasLyrics) ? 'Chords & lyrics' : 'Chords';
    function applyMode() {
      for (const sheet of sheets) {
        sheet.chords.hidden = !sheet.guide || mode !== 'guide';
        sheet.staff.hidden = !sheet.chords.hidden;
      }
      for (const button of toggle.querySelectorAll('button')) {
        button.setAttribute('aria-pressed', String(button.dataset.readerMode === mode));
      }
      const active = sheets[selected];
      if (active) Fingerings.show($('chord-fingerings'), active.chords.hidden ? active.staff : active.chords, song);
    }
    function jump(page) {
      score.scrollTop += page.getBoundingClientRect().top - score.getBoundingClientRect().top;
    }
    function show(index, shouldJump) {
      const sheet = sheets[index];
      const previous = sheets[selected];
      if (previous) {
        previous.page.removeAttribute('data-selected');
        previous.staff.removeAttribute('id');
        previous.chords.removeAttribute('id');
        previous.button.setAttribute('aria-pressed', 'false');
      }
      selected = index;
      sheet.page.dataset.selected = '';
      sheet.staff.id = 'score-original';
      sheet.chords.id = 'score-guide';
      sheet.button.setAttribute('aria-pressed', 'true');
      $('section-heading').textContent = song.sections[index].name;
      $('section-counter').textContent = 'Section ' + (index + 1) + ' / ' + sheets.length;
      $('phrase-jump').value = String(index);
      showSounding();
      applyMode();
      if (shouldJump) jump(sheet.page);
    }
    function select(index, shouldJump) {
      if (!sheets[index]) return;
      if (TabPlayback.isPlaying()) {
        browsingDuringPlay = true;
        show(index, shouldJump);
        return;
      }
      if (index !== startIndex) {
        startIndex = index;
        const sheet = sheets[index];
        const sequence = sheets.slice(index).map(s => s.playable);
        TabPlayback.mount($('reader-transport'), {song, score: sheet.playable, sequence,
          onSection: offset => {
            const target = index + offset;
            sounding = target;
            if (!browsingDuringPlay) show(target, true);
            else showSounding();
          },
          onState: playing => {
            if (startIndex !== index) return;
            sounding = playing ? (sounding < 0 ? index : sounding) : -1;
            showSounding();
            if (!playing) {
              if (selected >= 0 && selected !== index) {
                queueMicrotask(() => {
                  if (sheet.page.isConnected && startIndex === index && !TabPlayback.isPlaying()) select(selected, false);
                });
              }
              browsingDuringPlay = false;
            }
          },
          getBpm: () => Number(document.querySelector('.pt-bpm')?.value) || song.bpm, notify});
        if ((song.lastSection || 0) !== index) {
          song.lastSection = index;
          FretStore.saveSong({id: song.id, lastSection: index}).catch(() => notify('Could not save your section choice.'));
        }
      }
      show(index, shouldJump);
      if (DailyDrills.isCourse(song.id)) PracticeTools.refresh();
    }
    toggle.onclick = event => {
      const button = event.target.closest('[data-reader-mode]');
      if (!button) return;
      const anchor = sheets.find(sheet => sheet.page.getBoundingClientRect().bottom > score.getBoundingClientRect().top);
      mode = button.dataset.readerMode;
      write('reader-mode.' + song.id, mode);
      applyMode();
      if (anchor) jump(anchor.page);
    };
    $('phrase-jump').onchange = event => select(Number(event.target.value), true);
    $('sounding-phrase').onclick = () => {
      if (sounding >= 0) {
        browsingDuringPlay = false;
        show(sounding,true);
      }
    };
    select(Math.max(0, Math.min(sheets.length - 1, Number(song.lastSection) || 0)), true);
    let scrollFrame = 0;
    function trackReading() {
      scrollFrame = 0;
      const sheet = score.getBoundingClientRect();
      const dock = score.closest('.tab-viewer').querySelector('.reader-dock').getBoundingClientRect();
      const top = Math.max(sheet.top, dock.bottom, 0), bottom = Math.min(sheet.bottom, window.innerHeight);
      if (bottom - top < 24) return;
      const edge = top + Math.min(70,(bottom-top)/4);
      const index = sheets.findLastIndex(s => s.page.getBoundingClientRect().top <= edge);
      if (index >= 0 && index !== selected) select(index, false);
    }
    function queueReading() { if (!scrollFrame) scrollFrame = requestAnimationFrame(trackReading); }
    score.addEventListener('scroll',queueReading,{passive:true});
    window.addEventListener('scroll',queueReading,{passive:true});
    stopTrackingScore = () => {
      score.removeEventListener('scroll',queueReading);
      window.removeEventListener('scroll',queueReading);
      cancelAnimationFrame(scrollFrame);
    };
    if (!sheets.length) score.textContent = 'This song has no sections.';
  }

  function mountPracticeTools(target, song) {
    PracticeTools.mount(target, song, {notify, onSession, getSessions: () => sessions,
      selectLesson: name => {
        const index = song.sections.findIndex(section => section.name === name);
        if (index >= 0) {
          $('phrase-jump').value = String(index);
          $('phrase-jump').dispatchEvent(new Event('change'));
        }
      },
      openLesson: () => $('tab-viewer').scrollIntoView({block: 'start'}),
      rateDrill: (entry, steady) => onSession({...entry, drill: {...entry.drill, steady}, updatedAt: new Date().toISOString()})});
  }
  function buildPractice(song) {
    const cover=window.FretArtwork[song.id];
    $('practice-view').classList.toggle('course-record', DailyDrills.isCourse(song.id));
    const banner=document.querySelector('.song-banner');
    banner.classList.toggle('has-cover',!!cover);
    $('record-cover').hidden=!cover;
    banner.querySelector('.song-art').style.backgroundImage=cover?'url("'+cover.src+'")':'';
    if(cover){
      $('record-cover').href=cover.url;
      $('record-cover').title=cover.album+' · '+cover.artist;
      $('record-cover').innerHTML='<img src="'+escape(cover.src)+'" alt="'+escape(cover.album+' cover, '+cover.artist)+'">';
    }
    const tuning = String(song.tuning || 'Standard');
    const meta = [['tuning',/tuning$/i.test(tuning) ? tuning : tuning+' tuning'],['capo',Number(song.capo) ? 'Capo '+song.capo : 'No capo'],['tempo',(song.bpm || 90)+' BPM']];
    $('stand-kind').textContent = DailyDrills.isCourse(song.id) ? 'Guitar course' : 'On the stand';
    $('current-title').textContent = song.title;
    $('current-artist').textContent = song.artist || 'Personal tab';
    TabReader.renderRating($('current-rating'), song);
    $('song-meta').innerHTML = meta.map(([glyph,label])=>'<span class="song-chip">'+icon(glyph)+escape(label)+'</span>').join('');
    $('song-notes').value = song.notes || '';
    $('note-status').textContent = song.notes ? 'Saved' : '';
    mountPracticeTools($('practice-tools'),song);
    BackingVideo.mount(song);
    drawScore(song);
  }
  function renderWorld(preferred) {
    const pins=songs.filter(pinned).map(s=>s.id);
    if(world) {world.update(songs,pins,preferred);return;}
    world=BrowseViews.library($('scene-host'),{
      songs,pins,initialId:preferred,followsCenter:()=>route()==='library',onPin:togglePin,onDelete:confirmDelete,onImport:openImport,
      actionLabel:s=>route()==='practice' && s.id===selectedId?'Read tab':'Practice',
      onSelect:id=>{
        if(route()==='practice' && id===selectedId){
          $('tab-title').setAttribute('tabindex','-1');$('tab-title').focus({preventScroll:true});
          $('tab-viewer').scrollIntoView({block:'start'});return;
        }
        selectSong(id);
      }
    });
  }
  function renderSecondary() {
    const target = $('secondary-view');
    if (route() === 'library') {
      target.replaceChildren();
    } else if (route() === 'log') {
      BrowseViews.log(target,{sessions,songs,goal,onGoal:editGoal,onLog:day=>sessionForm(day),onEdit:entry=>sessionForm(null,entry)});
      $('world-journal').replaceChildren(target.querySelector('.jr-top'));
      PracticeTools.mount($('journal-clock'),freePractice,{notify,onSession,stopwatch:true});
    } else if (!current()) {
      target.innerHTML = '<section class="card empty-practice"><h2>Your music stand is ready</h2><p>Upload a tab to start practicing your first song.</p><button class="primary-button" id="empty-upload">'+icon('upload')+'Upload tab</button></section>';
      $('empty-upload').onclick = openImport;
      const tools = document.createElement('div');
      target.prepend(tools);
      mountPracticeTools(tools, freePractice);
    }
  }
  function renderPage() {
    if (!ready) return;
    const page = route(), song = current();
    if ($('focus-dialog').open) $('focus-dialog').close();
    if(page!=='log')$('world-journal').replaceChildren();
    document.body.dataset.view=page;
    document.title = 'Reps · '+labels[page];
    if (page !== 'log') renderWorld(requestedCase || (page==='practice'?song?.id:undefined));
    requestedCase=undefined;
    $('page-title').textContent = labels[page];
    $('log-practice').hidden = page !== 'log';
    $('upload').hidden = page === 'log';
    document.querySelectorAll('[data-route]').forEach(node => {
      if (node.dataset.route === page) node.setAttribute('aria-current','page');
      else node.removeAttribute('aria-current');
    });
    const showRoom = page === 'practice' && !!song;
    $('practice-view').hidden = !showRoom;
    $('secondary-view').hidden = showRoom;
    if (showRoom) {
      $('secondary-view').replaceChildren();
      buildPractice(song);
    }
    else {
      clearReader();
      BackingVideo.mount(null);
      PracticeTools.unmount();
      renderSecondary();
    }
    renderSidebar();
  }
  const dialog = $('action-dialog');
  function openDialog(title,content) {
    if (dialog.open) dialog.close();
    dialog.innerHTML = '<div class="dialog-heading"><h2 id="action-title">'+escape(title)+'</h2><button class="icon-button" id="dialog-close" aria-label="Close">'+icon('close')+'</button></div>'+content;
    $('dialog-close').onclick = () => dialog.close();
    dialog.showModal();
  }
  dialog.addEventListener('cancel',event=>{
    const back=dialog.querySelector('.session-choices [data-back]');
    if(back){event.preventDefault();back.click();}
  });
  dialog.addEventListener('close',()=>{
    if(dialog.open)return;
    dialog.classList.remove('picking-session-song');dialog.querySelector('.session-shelf')?.remove();
  });
  dialog.addEventListener('click',event => {
    if (event.target !== dialog) return;
    const b = dialog.getBoundingClientRect();
    if (event.clientX<b.left || event.clientX>b.right || event.clientY<b.top || event.clientY>b.bottom) dialog.close();
  });
  function confirmDelete(id) {
    const song = songs.find(item=>item.id === id);
    if (!song) return;
    openDialog('Remove song?','<p>Remove <strong>'+escape(song.title)+'</strong> and its notes from this device? Your practice log will keep its session history.</p><div class="dialog-buttons"><button class="plain-button" id="cancel-delete">Cancel</button><button class="danger-button" id="remove-song">Remove song</button></div>');
    $('cancel-delete').onclick = ()=>dialog.close();
    $('remove-song').onclick = async () => {
      try {
        await FretStore.deleteSong(id);
        songs = songs.filter(item=>item.id !== id);
        if (selectedId === id) {selectedId = songs[0]?.id || '';write('selected',selectedId);}
        dialog.close();renderPage();notify('Song removed.');
      } catch {notify('Could not remove this song. Try again.');}
    };
  }
  function showOptions() {
    const song = current();
    if (!song) return;
    openDialog(song.title,'<div class="dialog-stack"><button id="edit-song" class="plain-button">'+icon('edit')+'Edit song details</button><button id="pin-song" class="plain-button">'+icon('pin')+(pinned(song)?'Unpin song':'Pin song')+'</button><button id="choose-song" class="plain-button">'+icon('library')+'Choose another song</button></div>');
    $('edit-song').onclick = () => editSong(song);
    $('pin-song').onclick = () => {dialog.close();togglePin(song.id);};
    $('choose-song').onclick = () => {dialog.close();showShelf();};
  }
  function editSong(song) {
    openDialog('Song details','<form id="song-form"><label>Title<input name="title" maxlength="180" required></label><label>Artist<input name="artist" maxlength="180"></label><label>Tuning<input name="tuning" maxlength="60" required></label><div class="fields-row"><label>Capo fret<input name="capo" type="number" min="0" max="18" required></label><label>Tempo (BPM)<input name="bpm" type="number" min="30" max="300" required></label><label>Time signature<select name="meter"><option>2/4</option><option>3/4</option><option>4/4</option><option>6/8</option><option>9/8</option><option>12/8</option></select></label></div><label>Difficulty<select name="difficulty"></select></label><label>Playing style<select name="playingStyle"></select></label><div class="dialog-buttons"><button class="primary-button" type="submit">Save changes</button></div></form>');
    const form = $('song-form');
    const {difficulties, playingStyles, songs: defaults} = TabReader.ratings;
    for (const [key, choices, empty] of [['difficulty', difficulties, 'Unrated'], ['playingStyle', playingStyles, 'Unspecified']]) {
      const select = form.elements[key];
      const suggested = defaults[song.id]?.[key];
      select.add(new Option(suggested ? 'Suggested · ' + suggested : empty, ''));
      const saved = typeof song[key] === 'string' ? song[key] : '';
      for (const choice of new Set([...choices, ...(saved ? [saved] : [])])) select.add(new Option(choice, choice));
      select.value = saved;
    }
    for (const key of ['title','artist','tuning','capo','bpm','meter']) form.elements[key].value = song[key] ?? '';
    form.onsubmit = async event => {
      event.preventDefault();
      const fields = Object.fromEntries(new FormData(form));
      fields.title = fields.title.trim();fields.tuning = fields.tuning.trim();
      if (!fields.title || !fields.tuning) return;
      fields.capo = Number(fields.capo);fields.bpm = Number(fields.bpm);
      fields.difficulty = fields.difficulty || null;
      fields.playingStyle = fields.playingStyle || null;
      try {
        await update(song.id,fields);
        dialog.close();renderPage();
        const bpmField = document.querySelector('.pt-bpm');
        if (bpmField) {bpmField.value = fields.bpm;bpmField.dispatchEvent(new Event('change',{bubbles:true}));}
        notify('Song details saved.');
      } catch {notify('Could not save song details.');}
    };
  }
  function localDate(date) {
    return [date.getFullYear(),String(date.getMonth()+1).padStart(2,'0'),String(date.getDate()).padStart(2,'0')].join('-');
  }
  function sessionForm(day, existing) {
    const today=localDate(new Date());
    const choices=[freePractice,...songs];
    if(existing && !choices.some(s=>s.id===existing.songId))choices.push({id:existing.songId,title:existing.songTitle});
    openDialog(existing?'Edit session':'Log practice','<form id="log-form"><label>Practice date<input type="date" name="day" required></label><label>Duration in minutes<input type="number" name="minutes" min="0.01" max="1440" step="any" inputmode="decimal" required placeholder="e.g. 20"></label><div class="log-song-choice"><span>Song or exercise</span><input type="hidden" name="song"><button type="button" id="session-pick" class="plain-button" aria-label="Choose song or exercise"></button></div><label id="exercise-field" hidden>Exercise name<input name="exercise" maxlength="160" placeholder="e.g. Barre chord changes"></label><div class="log-form-error" role="alert"></div><div class="dialog-buttons">'+(existing?'<button id="delete-session" class="jr-delete" type="button">Delete session</button>':'')+'<button class="primary-button" type="submit">Save session</button></div></form>');
    const form=$('log-form'),f=form.elements;
    f.day.max=today;f.day.value=day || (existing?localDate(new Date(existing.endedAt)):today);
    const originalMinutes=existing?String(Number((existing.seconds/60).toFixed(3))):'';
    f.minutes.value=originalMinutes;
    f.song.value=existing?.songId || freePractice.id;
    f.song.onchange=()=>{$('exercise-field').hidden=f.song.value!=='__custom__';f.exercise.required=!$('exercise-field').hidden;};
    const pickButton=$('session-pick');
    const songName=()=>choices.find(s=>s.id===f.song.value)?.title || 'Other exercise…';
    pickButton.textContent=songName();
    pickButton.onclick=()=>{
      const chooser=document.createElement('section');
      const shelf=document.createElement('div');
      const nav=document.createElement('div');
      nav.className='session-choices';
      const originalHeading=$('action-title').textContent;
      form.hidden=true;dialog.classList.add('picking-session-song');
      $('action-title').textContent='Choose song or exercise';
      function finish(songId){
        if(songId!==undefined){
          f.song.value=songId;f.song.onchange();pickButton.textContent=songName();
        }
        chooser.remove();form.hidden=false;dialog.classList.remove('picking-session-song');
        $('action-title').textContent=originalHeading;
        if(songId==='__custom__')f.exercise.focus();else pickButton.focus();
      }
      for(const [label,id] of [['Free practice',freePractice.id],['Other exercise…','__custom__'],['Back',undefined]]){
        const b=document.createElement('button');b.type='button';b.className='plain-button';b.textContent=label;
        if(id===undefined)b.dataset.back='';
        b.onclick=()=>finish(id);nav.append(b);
      }
      chooser.className='session-shelf';chooser.append(nav,shelf);dialog.append(chooser);
      BrowseViews.library(shelf,{songs,pins:songs.filter(pinned).map(s=>s.id),initialId:f.song.value,
        useLabel:'Use for session',onSelect:finish});
      shelf.querySelector('input').focus();
    };
    const id=existing?.id || (crypto.randomUUID?.() || 'manual-'+Date.now()+'-'+Math.random().toString(36).slice(2));
    form.onsubmit=async event=>{
      event.preventDefault();
      const error=form.querySelector('.log-form-error');
      const seconds=existing && f.minutes.value===originalMinutes?existing.seconds:Math.round(Number(f.minutes.value)*60);
      const dateChanged=!existing || localDate(new Date(existing.endedAt))!==f.day.value;
      const end=dateChanged?(f.day.value===today?new Date():new Date(f.day.value+'T12:00:00')):new Date(existing.endedAt);
      if(!seconds || seconds<1 || seconds>86400 || !Number.isFinite(end.getTime()) || f.day.value>today || !form.reportValidity())return;
      const custom=f.song.value==='__custom__';
      const title=custom?f.exercise.value.trim():choices.find(s=>s.id===f.song.value)?.title;
      if(!title){error.textContent='Enter a name for this exercise.';return;}
      const entry={...existing,id,songTitle:title,songId:custom?'exercise:'+title.toLowerCase():f.song.value,seconds,endedAt:end.toISOString(),
        startedAt:existing && !dateChanged && existing.seconds===seconds?existing.startedAt:new Date(end.getTime()-seconds*1000).toISOString(),
        updatedAt:new Date().toISOString(),source:existing?.source || (existing?'timer':'manual')};
      const submit=form.querySelector('[type="submit"]');submit.disabled=true;
      try {await onSession(entry);dialog.close();notify('Practice session saved.');}
      catch {error.textContent='Could not save this session. Try again.';submit.disabled=false;}
    };
    if(existing)$('delete-session').onclick=()=>{
      openDialog('Delete session?','<p>Remove this '+escape(existing.songTitle)+' session from your history and practice totals?</p><div class="dialog-buttons"><button class="plain-button" id="keep-session">Keep session</button><button class="danger-button" id="confirm-session-delete">Delete session</button></div>');
      $('keep-session').onclick=()=>dialog.close();
      $('confirm-session-delete').onclick=async()=>{
        try{await FretStore.deleteSession(id);sessions=await FretStore.listSessions();dialog.close();renderPage();notify('Session deleted.');}
        catch{notify('Could not delete the session.');}
      };
    };
  }
  function editGoal() {
    openDialog('Daily practice goal','<form id="goal-form"><label>Minutes per day<input name="minutes" type="number" step="1" min="1" max="480" required value="'+goal+'"></label><div class="dialog-buttons"><button class="primary-button">Save goal</button></div></form>');
    $('goal-form').onsubmit = event => {event.preventDefault();goal=Number(event.currentTarget.elements.minutes.value);write('daily-goal',goal);renderGoal();if(route()==='log')renderSecondary();dialog.close();};
  }
  function backups() {
    openDialog('My workspace','<p>Your tabs, notes, and practice history are saved in this browser. To move your library to another device, export a backup and restore it there.</p><div class="dialog-stack"><button class="plain-button" id="export-data">'+icon('download')+'Export library backup</button><button class="plain-button" id="restore-data">'+icon('upload')+'Restore library backup</button><button class="plain-button" id="goal-settings">'+icon('target')+'Daily goal · '+goal+' min</button></div><input id="backup-file" type="file" accept="application/json,.json" hidden><div class="backup-info" role="status" id="backup-result"></div>');
    $('export-data').onclick = async () => {
      try {
        const file = await FretStore.exportBackup();
        const url = URL.createObjectURL(file), anchor = document.createElement('a');
        anchor.href = url;anchor.download='reps-backup-'+new Date().toISOString().slice(0,10)+'.json';
        document.body.append(anchor);anchor.click();anchor.remove();
        setTimeout(()=>URL.revokeObjectURL(url),60000);
        $('backup-result').textContent = 'Backup ready to save.';
      } catch { $('backup-result').textContent='Could not export this library. Please try again.'; }
    };
    $('restore-data').onclick = ()=>$('backup-file').click();
    $('goal-settings').onclick = editGoal;
    $('backup-file').onchange = async event => {
      const file = event.target.files[0];if (!file) return;
      try {
        const count = await FretStore.restoreBackup(file);
        [songs,sessions]=await Promise.all([FretStore.listSongs(),FretStore.listSessions()]);
        if (!current()) {selectedId=songs[0]?.id || '';write('selected',selectedId);}
        renderPage();
        $('backup-result').textContent='Restored '+count.songs+' song'+(count.songs===1?'':'s')+' and '+count.sessions+' session'+(count.sessions===1?'':'s')+'.';
      } catch(error) {$('backup-result').textContent=error.message || 'Could not restore this backup.';}
      event.target.value='';
    };
  }
  const focus = $('focus-dialog');
  $('focus-tab').onclick = () => {
    if (focus.open) {focus.close();return;}
    focus.append($('tab-viewer'));focus.showModal();
    SmartPractice.placeIndicator($('focus-tab'));
    $('focus-tab').innerHTML=icon('shrink');$('focus-tab').setAttribute('aria-label','Close expanded tab viewer');
    $('focus-tab').focus();
  };
  focus.onclose = () => {
    SmartPractice.placeIndicator(null);
    $('viewer-home').append($('tab-viewer'));
    $('focus-tab').innerHTML=icon('expand');$('focus-tab').setAttribute('aria-label','Expand tab viewer');
    $('focus-tab').focus({preventScroll:true});
  };
  $('song-notes').oninput = async event => {
    const song=current();if (!song) return;
    const version=++noteVersion, notes=event.target.value;
    song.notes=notes;$('note-status').textContent='Saving…';
    try {
      await FretStore.saveSong({id:song.id,notes});
      if (version===noteVersion && selectedId===song.id) $('note-status').textContent='Saved';
    } catch {if (selectedId===song.id) $('note-status').textContent='Save failed';}
  };
  $('pinned-songs').onclick = event => {const btn=event.target.closest('[data-song]');if (btn) {btn.closest('details')?.removeAttribute('open');showShelf(btn.dataset.song);}};
  $('switch-record').onclick=()=>showShelf();
  $('log-practice').onclick=()=>sessionForm();
  $('song-menu').onclick=showOptions;$('upload').onclick=openImport;
  $('daily-goal').onclick=editGoal;$('backups').onclick=backups;$('mobile-backups').onclick=backups;
  document.querySelector('.skip-link').addEventListener('click', event => {
    event.preventDefault();
    const main = $('main');
    main.focus({preventScroll: true});
    main.scrollIntoView({block: 'start'});
  });
  window.addEventListener('hashchange',() => {renderPage();window.scrollTo(0,0);});
  (async () => {
    try {
      await FretStore.ready(await TabReader.seeds());
      [songs,sessions]=await Promise.all([FretStore.listSongs(),FretStore.listSessions()]);
      if (!current()) selectedId=(songs.find(song=>song.id==='ive-seen-it-olivia-dean')||songs[0])?.id || '';
      ready=true;
      renderPage();
      // Reconcile any session that expired while the app was closed.
      if (current() && route()==='library') {PracticeTools.mount($('practice-tools'),current(),{notify,onSession});PracticeTools.unmount();}
    } catch {
      $('practice-view').hidden=true;$('secondary-view').hidden=false;
      $('secondary-view').innerHTML='<section class="card empty-practice"><h2>Unable to open this workspace</h2><p>Check that browser storage is available, then reopen Reps.</p><button class="plain-button" onclick="location.reload()">Try again</button></section>';
    }
  })();
})();
