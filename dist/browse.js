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

  let query = '';
  let sortOrder = 'library';

  function songRow(song, index, options) {
    const {selectedId, pins, onSelect, onPin, onDelete} = options;
    const pinned = pins.includes(song.id);
    const row = element('li', 'bv-song');
    const open = button('', 'bv-song-open', () => onSelect(song.id));
    open.setAttribute('aria-label', 'Practice ' + song.title);
    const art = element('span', 'bv-cover bv-cover-' + (song.id === 'scarborough-fair' ? 'photo' : ['strings', 'record', 'frets'][index % 3]));
    art.setAttribute('aria-hidden', 'true');
    const info = element('span', 'bv-song-info');
    info.append(element('strong', '', song.title), element('span', 'bv-artist', song.artist || 'Unknown artist'));
    open.append(art, info);
    const metadata = element('span', 'bv-song-metadata');
    const detail = song.type === 'pdf' ? 'PDF tab' : song.sections?.length ? song.sections.length + (song.sections.length === 1 ? ' section' : ' sections') : 'Text tab';
    metadata.append(element('span', '', detail));
    if (song.bpm) metadata.append(element('span', 'bv-tempo', song.bpm + ' BPM'));
    open.append(metadata);
    if (song.id === selectedId) row.classList.add('bv-current');
    const tools = element('div', 'bv-row-tools');
    const pinButton = iconButton((pinned ? 'Unpin ' : 'Pin ') + song.title, 'pin', () => onPin(song.id));
    pinButton.setAttribute('aria-pressed', String(pinned));
    const deleteButton = iconButton('Delete ' + song.title, 'trash', () => onDelete(song.id));
    tools.append(pinButton, deleteButton);
    row.append(open, tools);
    return row;
  }

  function library(container, options) {
    const {songs, pins, onImport} = options;
    const root = element('section', 'browse-view bv-library');
    const toolbar = element('div', 'bv-toolbar');
    const searchBox = element('label', 'bv-search');
    const input = element('input');
    input.type = 'search';
    input.placeholder = 'Search songs or artists';
    input.setAttribute('aria-label', 'Search songs or artists');
    input.value = query;
    searchBox.append(icon('search'), input);
    const sortWrap = element('label', 'bv-sort');
    const sort = element('select');
    sort.setAttribute('aria-label', 'Sort songs');
    [['library', 'Library order'], ['title', 'Title A–Z'], ['pins', 'Pinned first']].forEach(([value, label]) => {
      const option = element('option', '', label);
      option.value = value;
      sort.append(option);
    });
    sort.value = sortOrder;
    sortWrap.append(sort, icon('chevron'));
    toolbar.append(searchBox, sortWrap);

    const panel = element('div', 'bv-panel');
    const heading = element('div', 'bv-panel-heading');
    const count = element('span', 'bv-count');
    count.setAttribute('aria-live', 'polite');
    heading.append(element('h2', '', 'All songs'), count);
    const listArea = element('div', 'bv-list-area');
    panel.append(heading, listArea);
    function draw() {
      const phrase = query.trim().toLocaleLowerCase();
      const matching = songs.map((song, index) => ({song, index})).filter(({song}) =>
        (song.title + ' ' + (song.artist || '')).toLocaleLowerCase().includes(phrase)
      );
      if (sortOrder === 'title') matching.sort((a, b) => a.song.title.localeCompare(b.song.title));
      if (sortOrder === 'pins') matching.sort((a, b) => Number(pins.includes(b.song.id)) - Number(pins.includes(a.song.id)));
      count.textContent = matching.length + (matching.length === 1 ? ' song' : ' songs');
      if (!matching.length) {
        const empty = songs.length
          ? emptyState('search', 'No matching songs', 'Try another title or artist.', 'Clear search', () => {
            query = input.value = '';
            draw();
            input.focus();
          })
          : emptyState('library', 'Your song library is empty', 'Import a tab to put the first song on your stand.', 'Import tab', onImport);
        listArea.replaceChildren(empty);
        return;
      }
      const list = element('ul', 'bv-songs');
      for (const {song,index} of matching) list.append(songRow(song, index, options));
      listArea.replaceChildren(list);
    }
    input.addEventListener('input', () => { query = input.value; draw(); });
    sort.addEventListener('change', () => { sortOrder = sort.value; draw(); });
    draw();
    root.append(toolbar, panel);
    container.replaceChildren(root);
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

  function stat(glyph, label, value) {
    const card = element('div', 'bv-stat bv-panel');
    const caption = element('div', 'bv-stat-label');
    caption.append(icon(glyph), element('span', '', label));
    card.append(caption, element('strong', '', value));
    return card;
  }

  function activityPanel(days) {
    const panel = element('section', 'bv-panel bv-week');
    const heading = element('div', 'bv-panel-heading');
    const total = days.reduce((sum, day) => sum + day.seconds, 0);
    heading.append(element('h2', '', 'Last 7 days'), element('span', 'bv-count', duration(total) + ' practiced'));
    const chart = element('ol', 'bv-chart');
    chart.setAttribute('aria-label', 'Practice time by day');
    const maximum = Math.max(1, ...days.map(day => day.seconds));
    for (const day of days) {
      const label = day.date.toLocaleDateString(undefined, {weekday:'short'});
      const description = day.date.toLocaleDateString(undefined, {weekday:'long', month:'short', day:'numeric'}) + ', ' + duration(day.seconds);
      const column = element('li', 'bv-chart-column');
      column.setAttribute('aria-label', description);
      column.title = description;
      const track = element('span', 'bv-chart-track');
      track.setAttribute('aria-hidden', 'true');
      const bar = element('span', 'bv-chart-bar');
      bar.style.height = day.seconds ? 'max(4px, ' + (day.seconds / maximum * 100) + '%)' : '0';
      track.append(bar);
      column.append(track, element('span', 'bv-day', label));
      chart.append(column);
    }
    panel.append(heading, chart);
    return panel;
  }

  function sessionRow(session, songsById, today, yesterday) {
    const row = element('li', 'bv-session');
    const mark = element('span', 'bv-session-mark');
    mark.append(icon('music'));
    const name = session.songTitle || songsById.get(session.songId)?.title || 'Practice session';
    const date = new Date(session.endedAt);
    const dateKey = dayKey(date);
    const day = dateKey === today ? 'Today' : dateKey === yesterday ? 'Yesterday'
      : date.toLocaleDateString(undefined, {year:'numeric', month:'short', day:'numeric'});
    const time = date.toLocaleTimeString(undefined, {hour:'numeric',minute:'2-digit'});
    const details = element('div', 'bv-song-info');
    details.append(element('strong', '', name), element('span', 'bv-artist', day + ' · ' + time));
    row.append(mark, details, element('span', 'bv-session-duration', duration(session.seconds)));
    return row;
  }

  function log(container, {sessions, songs, onPractice}) {
    const root = element('section', 'browse-view bv-log');
    const valid = sessions.filter(session => Number.isFinite(new Date(session.endedAt).getTime()) && Number(session.seconds) > 0)
      .sort((a, b) => new Date(b.endedAt) - new Date(a.endedAt));
    const totals = new Map();
    let seconds = 0;
    for (const session of valid) {
      const key = dayKey(new Date(session.endedAt));
      const time = Number(session.seconds);
      totals.set(key, (totals.get(key) || 0) + time);
      seconds += time;
    }
    const stats = element('div', 'bv-stats');
    stats.append(stat('clock', 'Total practice', duration(seconds)), stat('sessions', 'Sessions', String(valid.length)), stat('days', 'Days practiced', String(totals.size)));
    const now = new Date();
    const days = Array.from({length: 7}, (_, index) => {
      const date = new Date(now.getFullYear(), now.getMonth(), now.getDate() - 6 + index);
      return {date, seconds:totals.get(dayKey(date)) || 0};
    });
    const panel = element('section', 'bv-panel');
    const heading = element('div', 'bv-panel-heading');
    heading.append(element('h2', '', 'Session history'));
    panel.append(heading);
    if (valid.length) {
      const songsById = new Map(songs.map(song => [song.id, song]));
      const list = element('ul', 'bv-songs');
      const today = dayKey(days[6].date), yesterday = dayKey(days[5].date);
      valid.forEach(session => list.append(sessionRow(session, songsById, today, yesterday)));
      panel.append(list);
    } else {
      panel.append(emptyState('clock', 'Your first session starts here', 'Finish a practice timer to add a session to your log.', 'Open practice room', onPractice));
    }
    root.append(stats, activityPanel(days), panel);
    container.replaceChildren(root);
  }

  window.BrowseViews = Object.freeze({library, log});
})();
