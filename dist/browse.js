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
    details.append(element('strong', '', name), element('span', 'bv-artist', day + ' · ' + (DailyDrills.isCourse(session.songId) && session.drill?.section ? session.drill.section : session.drill ? 'Daily drill' : session.source==='manual' ? 'Logged manually' : time)));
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
  let summaryRange = 'all';

  function heatmap(totals, records, onLog, today) {
    const panel = element('section','bv-panel jr-heatmap');
    const heading = element('div','bv-panel-heading');
    const select = element('select','jr-select');
    select.setAttribute('aria-label','Heatmap date range');
    const year = today.getFullYear();
    const years = new Set([year,year-1,...records.map(s=>new Date(s.endedAt).getFullYear())]);
    period ||= window.innerWidth < 640 ? '13w' : String(year);
    for (const [value,label] of [['13w','Last 13 weeks'],...Array.from(years).sort((a,b)=>b-a).map(y=>[String(y),String(y)])]) {
      const option = element('option','',label);option.value=value;select.append(option);
    }
    select.value=period;
    heading.append(element('h2','','Practice heatmap'),select);
    const plot = element('div','jr-heat-scroll');
    const detail = element('div','jr-day-detail');
    detail.setAttribute('aria-live','polite');
    const legend = element('div','jr-legend');
    legend.append(element('span','','Daily minutes'));
    for (const [level,label] of ['0','<15','15–29','30–59','60+'].entries()) {
      const key=element('span','jr-key');key.append(element('i','jr-color-'+level),document.createTextNode(label));legend.append(key);
    }
    const todayKey=localKey(today);
    function draw() {
      const rolling=period==='13w';
      const start=rolling ? offsetDay(today,-((today.getDay()+6)%7)-84) : new Date(Number(period),0,1,12);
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
          const level=seconds===0?0:seconds<900?1:seconds<1800?2:seconds<3600?3:4;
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
        btn.onclick=()=>pick(key);
        btn.onkeydown=e=>{
          const shift={ArrowDown:1,ArrowUp:-1,ArrowRight:7,ArrowLeft:-7}[e.key];
          if(!shift)return;
          e.preventDefault();const next=localKey(offsetDay(new Date(key+'T12:00:00'),shift));
          if(cells.has(next)){pick(next);cells.get(next).focus();}
        };
      }
      pick(active);
    }
    select.onchange=()=>{period=select.value;pickedDay=null;draw();};
    panel.append(heading,plot,legend,detail);draw();return panel;
  }

  function log(container, {sessions,songs,goal,onGoal,onLog,onEdit,onRefresh}) {
    const root=element('section','browse-view jr-home');
    const now=new Date(),today=localKey(now), totals=new Map(),bySong=new Map();
    const valid=sessions.filter(s=>s.seconds>0 && Number.isFinite(new Date(s.endedAt).getTime())).sort((a,b)=>new Date(b.endedAt)-new Date(a.endedAt));
    for(const session of valid){
      const day=localKey(new Date(session.endedAt));
      totals.set(day,(totals.get(day)||0)+session.seconds);
      const group=bySong.get(session.songId)||{name:session.songTitle,seconds:0};group.seconds+=session.seconds;bySong.set(session.songId,group);
    }
    let streak=0;
    let cursor=totals.has(today)?now:offsetDay(now,-1);
    while(totals.has(localKey(cursor))){streak++;cursor=offsetDay(cursor,-1);}
    const top=element('div','jr-top');
    const hero=element('section','jr-hero');
    const heroHead=element('div','jr-hero-head');
    const eyebrow=element('span','jr-kicker','Practice time');
    const range=element('select','jr-range');range.setAttribute('aria-label','Practice time period');
    for(const [value,label] of [['all','All time'],['week','This week'],['month','This month']]){
      const option=element('option','',label);option.value=value;range.append(option);
    }
    range.value=summaryRange;heroHead.append(eyebrow,range);
    const total=element('div','jr-total'),stats=element('div','jr-stats');
    function updateSummary(){
      summaryRange=range.value;
      const start=summaryRange==='week'?localKey(offsetDay(now,-((now.getDay()+6)%7))):summaryRange==='month'?localKey(new Date(now.getFullYear(),now.getMonth(),1)):'';
      const records=valid.filter(s=>{const key=localKey(new Date(s.endedAt));return key>=start && key<=today;});
      const time=records.reduce((sum,s)=>sum+s.seconds,0);
      const mins=Math.floor(time/60);
      total.replaceChildren(document.createTextNode(String(Math.floor(mins/60))),element('small','','h'),document.createTextNode(String(mins%60).padStart(2,'0')),element('small','','m'));
      if(time>0 && time<60)total.replaceChildren(document.createTextNode(String(time)),element('small','','sec'));
      total.setAttribute('aria-label',duration(time));
      stats.replaceChildren();
      const days=new Set(records.map(s=>localKey(new Date(s.endedAt)))).size;
      for(const [label,value] of [['Sessions',records.length],['Days practiced',days],['Current streak',streak+'d']]){
        const stat=element('div');stat.append(element('strong','',String(value)),element('span','',label));stats.append(stat);
      }
    }
    range.onchange=updateSummary;updateSummary();
    hero.append(heroHead,total,stats);
    const live=element('section','bv-panel jr-live');
    const clock=element('div');clock.id='journal-clock';
    const goalButton=button('','jr-goal',onGoal);
    const goalLine=element('span','jr-goal-line');
    goalLine.append(element('strong','','Today’s goal'),element('span','',duration(totals.get(today)||0)+' / '+goal+' min'));
    const track=element('span','jr-goal-track'), bar=element('i');bar.style.width=Math.min(100,(totals.get(today)||0)/(goal*60)*100)+'%';track.append(bar);
    goalButton.append(goalLine,track);live.append(clock,goalButton);top.append(hero,live);
    const history=element('section','bv-panel');const head=element('div','bv-panel-heading');
    head.append(element('h2','','Recent sessions'),element('span','bv-count',String(valid.length)));history.append(head);
    if(valid.length){
      const rows=element('ul','bv-songs');
      const songsById=new Map(songs.map(s=>[s.id,s]));
      valid.slice(0,historyLimit).forEach(s=>{
        const row=sessionRow(s,songsById,dayKey(now),dayKey(offsetDay(now,-1)));
        const edit=button('Edit','jr-edit',()=>onEdit(s));edit.setAttribute('aria-label','Edit session for '+s.songTitle);row.append(edit);rows.append(row);
      });
      history.append(rows);
      if(valid.length>historyLimit)history.append(button('Show more sessions','jr-more',()=>{historyLimit+=12;onRefresh();}));
    } else history.append(element('p','jr-empty','Start the stopwatch or log a past practice to see it here.'));
    const ranked=element('section','bv-panel');const rankHead=element('div','bv-panel-heading');
    rankHead.append(element('h2','','Most practiced'));ranked.append(rankHead);
    const ranking=Array.from(bySong.values()).sort((a,b)=>b.seconds-a.seconds).slice(0,5);
    for(const [i,g] of ranking.entries()){
      const row=element('div','jr-rank');const fill=element('i');fill.style.width=(g.seconds/ranking[0].seconds*100)+'%';
      const line=element('span','jr-rank-bar');line.append(fill);row.append(element('small','',String(i+1)),element('strong','',g.name),element('span','',duration(g.seconds)),line);ranked.append(row);
    }
    if(!ranking.length)ranked.append(element('p','jr-empty','Your most-practiced songs and exercises will appear here.'));
    const lower=element('div','jr-lower');lower.append(history,ranked);
    root.append(top,heatmap(totals,valid,onLog,now),lower);container.replaceChildren(root);
  }

  window.BrowseViews = Object.freeze({library, log});
})();
