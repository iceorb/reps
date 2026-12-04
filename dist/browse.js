(() => {
  'use strict';

  const paths = {
    search: '<circle cx="10.8" cy="10.8" r="6.8"/><path d="m16 16 4.6 4.6"/>',
    pin: '<path d="m9 3 8.5 0-1.5 3v4l3.2 3.2v1.3h-13v-1.3L9.5 10V6L8 3Z" transform="rotate(24 12 12)"/><path d="m11.1 14.5-3 6.6"/>',
    trash: '<path d="M4.5 7h15M9 7V4.5h6V7m-9 0 1 13h10l1-13M10 10v7m4-7v7"/>',
    library: '<rect x="3" y="4" width="4" height="16" rx="1"/><rect x="8.5" y="4" width="4" height="16" rx="1"/><path d="m14.5 5 3.5-1 3.5 15-3.5 1z"/>',
    clock: '<circle cx="12" cy="13" r="8.5"/><path d="M12 8v5l3.5 2"/>',
    sessions: '<rect x="3.5" y="5" width="17" height="16" rx="2"/><path d="M7.5 3v4m9-4v4m-13 3.5h17m-12 4h2m2.5 0h2"/>',
    days: '<path d="M3 19h18M6 15v-4m4.5 4V5m4.5 10V9m4 6v-3"/>',
    music: '<path d="M9 17V6l10-2v10"/><ellipse cx="6" cy="17.5" rx="3" ry="2.5"/><ellipse cx="16" cy="14.5" rx="3" ry="2.5"/>',
    chevron: '<path d="m7.3 9.5 4.7 4.7 4.7-4.7"/>',
    play: '<path d="m8 5 11 7-11 7Z"/>'
  };

  function element(tag, className, text) {
    const node = document.createElement(tag);
    if (className) node.className = className;
    if (text !== undefined) node.textContent = text;
    return node;
  }

  function icon(name) {
    const svg = document.createElementNS('http://www.w3.org/2000/svg', 'svg');
    svg.setAttribute('viewBox', '0 0 24 24');
    svg.setAttribute('fill', 'none');
    svg.setAttribute('stroke', 'currentColor');
    svg.setAttribute('stroke-width', '1.6');
    svg.setAttribute('stroke-linecap', 'round');
    svg.setAttribute('stroke-linejoin', 'round');
    svg.setAttribute('aria-hidden', 'true');
    svg.innerHTML = paths[name];
    return svg;
  }

  function button(label, className, handler, glyph) {
    const node = element('button', className);
    node.type = 'button';
    if (glyph) node.append(icon(glyph));
    node.append(document.createTextNode(label));
    node.addEventListener('click', handler);
    return node;
  }

  function iconButton(label, glyph, handler) {
    const node = button('', 'bv-icon-button', handler, glyph);
    node.setAttribute('aria-label', label);
    node.title = label;
    return node;
  }

  function emptyState(glyph, title, description, actionLabel, action) {
    const panel = element('div', 'bv-empty');
    const mark = element('span', 'bv-empty-mark');
    mark.append(icon(glyph));
    panel.append(mark, element('h3', '', title), element('p', '', description));
    if (action) panel.append(button(actionLabel, 'bv-action', action));
    return panel;
  }

  function library(container, options) {
    let {songs,pins} = options;
    const {onImport,onSelect,onPin,onDelete,initialId} = options;
    const root = element('section', 'browse-view bv-library case-selector');
    const toolbar = element('div', 'bv-toolbar');
    const search = element('label','bv-search');
    const input = element('input');
    input.type='search'; input.placeholder='Search';
    input.setAttribute('aria-label','Search songs, artists, difficulty or playing style');
    search.append(icon('search'),input);
    const sortWrap=element('label','bv-sort'), sort=element('select');
    sort.setAttribute('aria-label','Sort songs');
    for(const [id,title] of [['library','Library order'],['title','Title A–Z'],['pins','Pinned first']]) {
      sort.add(new Option(title,id));
    }
    sortWrap.append(sort,icon('chevron'));toolbar.append(search,sortWrap);

    const stage=element('div','case-shelf');
    const collection=document.createElement('fret-collection');
    const rail=element('div','case-rail');
    rail.setAttribute('role','group');rail.setAttribute('aria-label','Song cases');
    const detail=element('div','case-detail');
    const heading=element('div','case-caption'), title=element('strong'), artist=element('span');
    const rating=element('span','case-rating');
    heading.setAttribute('aria-live','polite');heading.append(title,artist,rating);
    const actions=element('div','case-actions');
    const use=button(options.useLabel||'Practice','case-use',()=>{if(active)onSelect(active.id);});
    actions.append(use);
    let pin;
    if(onPin){
      pin=iconButton('Pin song','pin',()=>{if(active)onPin(active.id);});
      actions.append(pin);
    }
    if(onDelete) actions.append(iconButton('Remove song','trash',()=>{if(active)onDelete(active.id);}));
    detail.append(heading,actions);
    const empty=element('div','case-empty');
    stage.append(collection,detail,rail);
    root.append(toolbar,stage,empty);

    let active=null, matching=[], catalogKey='';
    const keyFor=records=>JSON.stringify(records.map(s=>[s.id,s.title,s.artist,s.bpm,s.type,s.difficulty,s.playingStyle]));
    function select(song) {
      active=song;
      detail.hidden=!song;
      if(song){
        if(options.actionLabel)use.textContent=options.actionLabel(song);
        title.textContent=song.title;
        artist.textContent=song.artist||'';
        TabReader.renderRating(rating,song);
        if(pin){
          const pinned=pins.includes(song.id);
          pin.title=pinned?'Unpin song':'Pin song';
          pin.setAttribute('aria-label',pin.title);
          pin.setAttribute('aria-pressed',String(pinned));
        }
      }
      for(const b of rail.children) b.setAttribute('aria-pressed',String(b.dataset.song===song?.id));
    }
    collection.addEventListener('casechange',event=>select(event.detail));
    collection.addEventListener('caseready',()=>{
      stage.classList.add('with-scene');
      if(active)collection.select(active);
    });
    collection.addEventListener('caseunavailable',()=>stage.classList.remove('with-scene'));
    rail.onclick=e=>{
      const b=e.target.closest('button[data-song]');
      if(!b)return;
      const song=matching.find(s=>s.id===b.dataset.song);
      select(song);
      if(stage.classList.contains('with-scene')) collection.select(song);
      else detail.scrollIntoView?.({block:'nearest'});
    };
    function draw(preferred) {
      catalogKey=keyFor(songs);
      const phrase=input.value.trim().toLocaleLowerCase();
      matching=songs.filter(s=>[s.title,s.artist,TabReader.arrangementRating(s).summary].filter(Boolean)
        .join(' ').toLocaleLowerCase().includes(phrase));
      if(sort.value==='title')matching.sort((a,b)=>a.title.localeCompare(b.title));
      if(sort.value==='pins')matching.sort((a,b)=>Number(pins.includes(b.id))-Number(pins.includes(a.id)));
      collection.followsCenter = options.followsCenter?.() === true;
      const song=matching.find(s=>s.id===preferred) || (collection.followsCenter ? matching[0] : null);
      collection.records=matching;
      collection.refresh?.();
      rail.replaceChildren();
      for(const s of matching){
        const b=element('button','case-spine');
        b.type='button';b.dataset.song=s.id;
        b.setAttribute('aria-label','Select '+s.title+(s.artist?' by '+s.artist:''));
        const artwork=element('span','case-cover bv-cover');
        const cover=window.FretArtwork[s.id];
        if(cover){const img=element('img');img.src=cover.src;img.alt='';img.loading='lazy';artwork.append(img);}
        const caption=element('span','case-spine-caption');
        caption.append(element('strong','',s.title),element('small','',s.artist||'Uploaded tab'));
        b.append(artwork,caption);rail.append(b);
      }
      stage.hidden=!matching.length;empty.replaceChildren();
      if(!matching.length){
        empty.append(songs.length?emptyState('search','No matching songs','Try a title, artist, difficulty or playing style.','Clear search',()=>{
          input.value='';draw();input.focus();
        }):emptyState('library','Your song library is empty','Import a tab to add a case.',onImport?'Import tab':'',onImport));
      }
      select(song||null);
      if(song && stage.classList.contains('with-scene'))collection.select(song);
    }
    input.oninput=()=>draw(active?.id);sort.onchange=()=>draw(active?.id);
    draw(initialId);
    container.replaceChildren(root);
    import('./collection.js').catch(()=>{collection.hidden=true;});
    return {
      update(records, pinnedIds, preferred) {
        const centerMode = options.followsCenter?.() === true;
        const rebuild=collection.followsCenter !== centerMode || input.value!=='' || sort.value==='pins' || keyFor(records)!==catalogKey;
        songs=records; pins=pinnedIds;
        if(rebuild){input.value='';draw(preferred ?? (centerMode ? active?.id : null));return;}
        const song=matching.find(s=>s.id===preferred) || (centerMode ? active || matching[0] : null);
        select(song||null);
        if(!stage.classList.contains('with-scene'))return;
        if(song && collection.selected!==song)collection.select(song);
        if(!song && collection.selected)collection.select(null);
      }
    };
  }

  function duration(rawSeconds) {
    const seconds = Math.max(0, Math.floor(Number(rawSeconds) || 0));
    const minutes = Math.floor(seconds / 60);
    if (minutes >= 60) return Math.floor(minutes / 60) + ' hr' + (minutes % 60 ? ' ' + minutes % 60 + ' min' : '');
    if (minutes) return minutes + ' min' + (seconds % 60 ? ' ' + seconds % 60 + ' sec' : '');
    return seconds ? seconds + ' sec' : '0 min';
  }

  function dayKey(date) {
    return date.getFullYear() + '-' + (date.getMonth() + 1) + '-' + date.getDate();
  }

  function sessionRow(session, songsById, today, yesterday) {
    const row = element('li', 'bv-session');
    const mark = element('span', 'bv-session-mark');
    const cover=window.FretArtwork[session.songId];
    if(cover){const image=element('img');image.src=cover.src;image.alt='';mark.append(image);}else mark.append(icon('music'));
    const name = session.songTitle || songsById.get(session.songId)?.title || 'Practice session';
    const date = new Date(session.endedAt);
    const dateKey = dayKey(date);
    const day = dateKey === today ? 'Today' : dateKey === yesterday ? 'Yesterday'
      : date.toLocaleDateString(undefined, {year:'numeric', month:'short', day:'numeric'});
    const time = date.toLocaleTimeString(undefined, {hour:'numeric',minute:'2-digit'});
    const details = element('div', 'bv-song-info');
    details.append(element('strong', '', name), element('span', 'bv-artist', day + ' · ' + (DailyDrills.isCourse(session.songId) && session.drill?.section ? session.drill.section : session.drill ? 'Daily drill' : session.source==='manual' ? 'Logged manually' : session.source==='smart' ? 'Smart timer' : time)));
    row.append(mark, details, element('span', 'bv-session-duration', duration(session.seconds)));
    return row;
  }

  function localKey(date) {
    const pad = n => String(n).padStart(2,'0');
    return date.getFullYear()+'-'+pad(date.getMonth()+1)+'-'+pad(date.getDate());
  }
  function offsetDay(date, amount) {
    return new Date(date.getFullYear(), date.getMonth(), date.getDate()+amount, 12);
  }
  const displayDate = (date, options) => date.toLocaleDateString(undefined, options);
  let period, pickedDay;
  let historyLimit = 6;
  let focusedDay = null;
  let journalClockOpen = false;
  let practiceRange = 'all';

  function heatmap(totals, records, onLog, today, onSelect) {
    const panel = element('section','bv-panel jr-heatmap');
    const heading = element('div','bv-panel-heading');
    const select = element('select','jr-select');
    select.setAttribute('aria-label','Heatmap date range');
    const year = today.getFullYear();
    const years = new Set([year,year-1,...records.map(s=>new Date(s.endedAt).getFullYear())]);
    period ||= '12w';
    for (const [value,label] of [['4w','Last 4 weeks'],['12w','Last 12 weeks'],...Array.from(years).sort((a,b)=>b-a).map(y=>[String(y),String(y)])]) {
      const option = element('option','',label);option.value=value;select.append(option);
    }
    select.value=period;
    heading.append(element('h2','','Practice calendar'),select);
    const plot = element('div','jr-heat-scroll');
    const detail = element('div','jr-day-detail');
    detail.setAttribute('aria-live','polite');
    const legend = element('div','jr-legend');
    legend.append(element('span','','Daily minutes'));
    for (const [level,label] of ['0','<5','5–9','10–29','30+'].entries()) {
      const key=element('span','jr-key');key.append(element('i','jr-color-'+level),document.createTextNode(label));legend.append(key);
    }
    const todayKey=localKey(today);
    let pickDay;
    function draw() {
      const rolling=period.endsWith('w');
      const start=rolling ? offsetDay(today,-((today.getDay()+6)%7)-(parseInt(period,10)-1)*7) : new Date(Number(period),0,1,12);
      const end=rolling ? today : new Date(Number(period),11,31,12);
      const monday=offsetDay(start,-((start.getDay()+6)%7));
      const weeks=Math.floor((Date.UTC(end.getFullYear(),end.getMonth(),end.getDate())-Date.UTC(monday.getFullYear(),monday.getMonth(),monday.getDate())) / 604800000)+1;
      const grid=element('div','jr-heat-grid');
      grid.style.setProperty('--weeks',weeks);
      grid.style.minWidth=(weeks * 12 + 32)+'px';
      grid.setAttribute('role','group');
      grid.setAttribute('aria-label','Daily practice time, Monday through Sunday');
      for(const [row,name] of [[2,'Mon'],[4,'Wed'],[6,'Fri'],[8,'Sun']]){
        const lab=element('span','jr-weekday',name);lab.style.gridArea=row+' / 1';grid.append(lab);
      }
      const cells=new Map();
      const startKey=localKey(start), endKey=localKey(end);
      let previousMonth=-1, labelWeek=-3;
      for(let w=0;w<weeks;w++){
        const week=offsetDay(monday,w*7);
        const monthDay=w===0 ? start : week;
        if(monthDay.getMonth()!==previousMonth && w-labelWeek>=2 && w<weeks-1){
          const m=element('span','jr-month',displayDate(monthDay,{month:'short'}));
          m.style.gridArea='1 / '+(w+2);grid.append(m);previousMonth=monthDay.getMonth();labelWeek=w;
        }
        for(let d=0;d<7;d++){
          const date=offsetDay(week,d), key=localKey(date);
          if(key<startKey || key>endKey)continue;
          const seconds=totals.get(key)||0;
          const level=seconds===0?0:seconds<300?1:seconds<600?2:seconds<1800?3:4;
          const btn=element('button','jr-day jr-color-'+level);
          btn.type='button';btn.style.gridArea=(d+2)+' / '+(w+2);btn.dataset.day=key;
          const label=displayDate(date,{weekday:'long',month:'long',day:'numeric',year:'numeric'})+', '+duration(seconds);
          btn.title=label;btn.setAttribute('aria-label',label);
          if(key===todayKey)btn.classList.add('jr-today');
          btn.disabled=key>todayKey;
          grid.append(btn);if(!btn.disabled)cells.set(key,btn);
        }
      }
      plot.replaceChildren(grid);
      const active = cells.has(pickedDay)?pickedDay:(cells.has(todayKey)?todayKey:Array.from(cells.keys()).sort().pop());
      function pick(key) {
        if(!cells.has(key))return;
        if(cells.has(pickedDay)){cells.get(pickedDay).setAttribute('aria-pressed','false');cells.get(pickedDay).tabIndex=-1;}
        pickedDay=key;
        const btn=cells.get(key);btn.setAttribute('aria-pressed','true');btn.tabIndex=0;
        const list=records.filter(s=>localKey(new Date(s.endedAt))===key);
        const date=new Date(key+'T12:00:00');
        const title=element('strong','',displayDate(date,{weekday:'short',month:'short',day:'numeric',year:'numeric'}));
        const summary=element('span','',duration(totals.get(key)||0)+' · '+list.length+(list.length===1?' session':' sessions'));
        const action=button('Log this day','jr-link',()=>onLog(key));
        const top=element('div','jr-detail-top');top.append(title,summary,action);
        detail.replaceChildren(top);
        for(const session of list)detail.append(element('p','',session.songTitle+' · '+duration(session.seconds)));
      }
      for(const [key,btn] of cells) {
        btn.tabIndex=-1;btn.setAttribute('aria-pressed','false');
        btn.onclick=()=>{pick(key);onSelect(key);};
        btn.onkeydown=e=>{
          const shift={ArrowDown:1,ArrowUp:-1,ArrowRight:7,ArrowLeft:-7}[e.key];
          if(!shift)return;
          e.preventDefault();const next=localKey(offsetDay(new Date(key+'T12:00:00'),shift));
          if(cells.has(next)){pick(next);onSelect(next);cells.get(next).focus();}
        };
      }
      pick(active);
      pickDay = pick;
    }
    panel.addEventListener('selectday', event => pickDay(event.detail));
    select.onchange=()=>{period=select.value;pickedDay=null;draw();onSelect(null);};
    panel.append(heading,plot,legend,detail);draw();return panel;
  }

  function log(container, {sessions,songs,goal,onGoal,onLog,onEdit}) {
    const root = element('section', 'browse-view jr-home');
    const now = new Date(), today = localKey(now);
    const valid = sessions.filter(s => s.seconds > 0 && Number.isFinite(new Date(s.endedAt).getTime())
      && localKey(new Date(s.endedAt)) <= today).sort((a,b) => new Date(b.endedAt) - new Date(a.endedAt));
    const totals = new Map();
    for (const session of valid) {
      const key = localKey(new Date(session.endedAt));
      totals.set(key, (totals.get(key) || 0) + session.seconds);
    }

    const top = element('div','jr-top'), weekCard = element('section','bv-panel jr-week-card');
    const live = element('section','bv-panel jr-live'), clock = element('div');
    clock.id = 'journal-clock';
    const todaySeconds = totals.get(today) || 0;
    const goalButton = button('','jr-goal',onGoal), goalLine = element('span','jr-goal-line');
    goalLine.append(element('strong','', todaySeconds >= goal * 60 ? 'Daily goal reached' : 'Today’s goal'),
      element('span','',duration(todaySeconds) + ' of ' + goal + ' min'));
    const track = element('span','jr-goal-track'), bar = element('i');
    bar.style.width = Math.min(100, todaySeconds/(goal*60)*100)+'%';
    track.append(bar); goalButton.append(goalLine,track);
    const stopwatch = element('details','jr-stopwatch');
    stopwatch.open = journalClockOpen;
    stopwatch.addEventListener('toggle',() => {journalClockOpen = stopwatch.open;});
    stopwatch.append(element('summary','','Free-practice stopwatch'),clock);
    live.append(goalButton,stopwatch); top.append(weekCard,live);

    const history = element('section','bv-panel');
    const songsById = new Map(songs.map(s => [s.id,s]));
    function showHistory() {
      const records = focusedDay ? valid.filter(s => localKey(new Date(s.endedAt)) === focusedDay) : valid;
      const head = element('div','bv-panel-heading');
      head.append(element('h2','',focusedDay ? displayDate(new Date(focusedDay+'T12:00:00'),{month:'short',day:'numeric'})+' sessions' : 'Recent sessions'));
      if (focusedDay) head.append(button('Show all','jr-link',() => selectDay(null)));
      else head.append(element('span','bv-count',String(records.length)));
      history.replaceChildren(head);
      if (!records.length) {
        history.append(element('p','jr-empty',focusedDay ? 'No sessions logged on this day.' : 'Practice a song or log a session to start your history.'));
        return;
      }
      const rows = element('ul','bv-songs');
      for (const s of records.slice(0,historyLimit)) {
        const row = sessionRow(s,songsById,dayKey(now),dayKey(offsetDay(now,-1)));
        const edit = button('Edit','jr-edit',() => onEdit(s));
        edit.setAttribute('aria-label','Edit session for '+s.songTitle); row.append(edit);
        rows.append(row);
      }
      history.append(rows);
      if (records.length > historyLimit) history.append(button('Show more sessions','jr-more',() => {historyLimit += 12;showHistory();}));
    }

    function selectDay(key) {
      focusedDay = key;
      historyLimit = 6;
      if (!key) calendar.dispatchEvent(new CustomEvent('selectday',{detail:today}));
      showWeek(); showHistory();
    }
    function showWeek() {
      const focus = new Date((focusedDay || today)+'T12:00:00');
      const start = offsetDay(focus, -((focus.getDay()+6)%7));
      const days = Array.from({length:7},(_,i) => offsetDay(start,i));
      const seconds = days.map(d => totals.get(localKey(d)) || 0);
      const max = Math.max(goal * 60, ...seconds, 1);
      const heading = element('div','bv-panel-heading');
      const currentWeek = days.some(d => localKey(d) === today);
      heading.append(element('h2','',currentWeek ? 'This week' : 'Week of '+displayDate(start,{month:'short',day:'numeric'})));
      if (focusedDay) heading.append(button('Today','jr-link',() => selectDay(null)));
      const total = element('strong','jr-week-total', duration(seconds.reduce((a,b) => a+b,0)));
      const chart = element('div','jr-week-chart'); chart.setAttribute('role','group'); chart.setAttribute('aria-label','Practice by weekday');
      days.forEach((day,i) => {
        const key = localKey(day);
        const b = button('','jr-week-day',() => {
          selectDay(key);calendar.dispatchEvent(new CustomEvent('selectday',{detail:key}));
          const picked = weekCard.querySelector('[aria-pressed=true]'); picked?.focus({preventScroll:true});
        });
        b.setAttribute('aria-pressed',String(key === (focusedDay || today)));
        b.setAttribute('aria-label',displayDate(day,{weekday:'long',month:'long',day:'numeric',year:'numeric'})+', '+duration(seconds[i]));
        b.disabled = key > today;
        const slot = element('span','jr-week-track'), fill = element('i');
        fill.style.height = seconds[i] ? Math.max(4,100*seconds[i]/max)+'%' : '0';
        slot.append(fill);b.append(slot,element('span','', displayDate(day,{weekday:'narrow'})));chart.append(b);
      });
      const detail = element('p','jr-week-detail',displayDate(focus,{weekday:'long',month:'short',day:'numeric'})+' · '+duration(totals.get(localKey(focus)) || 0));
      weekCard.replaceChildren(heading,total,chart,detail);
    }

    const playable = valid.filter(s => s.songId && s.songId !== 'general-practice'
      && !s.songId.startsWith('exercise:') && !s.drill && !DailyDrills.isCourse(s.songId));
    const distinct = new Set(playable.map(s => window.FretArtwork[s.songId]?.url || s.songId));
    const passport = element('section','bv-panel jr-passport'), passportHead = element('div','bv-panel-heading');
    passportHead.append(element('h2','','Guitar passport'));passport.append(passportHead);
    const first = playable.at(-1);
    if (first) {
      const stamp = element('div','jr-stamp'), image = element('div','bv-session-mark');
      const artwork = window.FretArtwork[first.songId];
      if (artwork) { const thumb = element('img');thumb.alt='';thumb.src=artwork.src;image.append(thumb); }
      else image.append(icon('music'));
      const label = element('div','jr-stamp-name');
      label.append(element('small','','First song practiced'),element('strong','',first.songTitle),
        element('span','',displayDate(new Date(first.endedAt),{month:'long',day:'numeric',year:'numeric'})));
      stamp.append(image,label);passport.append(stamp);
    } else passport.append(element('p','jr-empty','Practice a song to add your first entry.'));
    const facts = element('div','jr-passport-facts');
    const allSeconds = [...totals.values()].reduce((a,b)=>a+b,0);
    for (const [value,label] of [[distinct.size,'Songs practiced'],[totals.size,'Days played'],[duration(allSeconds),'Total practice']]) {
      const fact = element('div');fact.append(element('strong','',String(value)),element('span','',label));facts.append(fact);
    }
    passport.append(facts);
    const more = element('details','jr-passport-more');
    const summary = element('summary','','Practice totals'), range = element('select','jr-select');
    range.setAttribute('aria-label','Totals period');
    for (const [value,title] of [['all','All time'],['month','This month'],['week','This week']]) range.add(new Option(title,value));
    range.value = practiceRange;
    const report = element('p'), ranked = element('ol','jr-passport-ranking');
    function showMore() {
      practiceRange = range.value;
      const from = practiceRange === 'week' ? localKey(offsetDay(now,-((now.getDay()+6)%7)))
        : practiceRange === 'month' ? localKey(new Date(now.getFullYear(),now.getMonth(),1)) : '';
      const entries = valid.filter(s => localKey(new Date(s.endedAt)) >= from);
      const grouped = new Map();
      for (const s of entries) {
        const item = grouped.get(s.songId) || {name:s.songTitle,seconds:0};
        item.seconds += s.seconds;grouped.set(s.songId,item);
      }
      let streak = 0, cursor = totals.has(today) ? now : offsetDay(now,-1);
      while (totals.has(localKey(cursor))) {streak++;cursor=offsetDay(cursor,-1);}
      report.textContent = duration(entries.reduce((sum,s)=>sum+s.seconds,0))+' · '+entries.length+' sessions · '+streak+' day streak';
      ranked.replaceChildren(...Array.from(grouped.values()).sort((a,b)=>b.seconds-a.seconds).slice(0,5)
        .map(g=>element('li','',g.name+' · '+duration(g.seconds))));
    }
    showMore();range.onchange=showMore;more.append(summary,range,report,ranked);passport.append(more);
    const calendar = heatmap(totals,valid,onLog,now,selectDay);
    showWeek(); showHistory();
    const lower = element('div','jr-lower'); lower.append(passport,history);
    root.append(top,calendar,lower);container.replaceChildren(root);
  }

  window.BrowseViews = Object.freeze({library, log});
})();
