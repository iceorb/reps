(() => {
  'use strict';
  const songID = 'first-position', seconds = 360;
  const phases = ['Find the notes', 'Work on the movement', 'Try from memory', 'Play the phrase'];
  const books = new Map([[songID, 'daily-drills'], ['moving-voices', 'moving-voices-lessons']]);
  const catalogs = new Map();

  function progress(sessions, level, count, courseID = songID) {
    const passed = new Set();
    let latest;
    for (const s of sessions) {
      const i = s.drill?.level;
      const practicedSeconds = Number(s.seconds) + Math.max(0, Number(s.drill?.priorDaySeconds) || 0);
      if (s.songId !== courseID || practicedSeconds < seconds || !Number.isInteger(i) || i < 0 || i >= count) continue;
      if (s.drill.steady === true) passed.add(i);
      if (i === level && (!latest || Date.parse(s.endedAt) > Date.parse(latest.endedAt) ||
          (s.endedAt === latest.endedAt && s.id > latest.id))) latest = s;
    }
    return {passed, latest};
  }

  function mount(panel, {song, getSessions, start, toggle, finish, rate, select, openTab, notify}) {
    panel.innerHTML = '<header><strong></strong><small></small></header><h3></h3><p class="drill-pattern"></p>' +
      '<div class="drill-stage" hidden><progress max="360" aria-label="Lesson progress"></progress><strong></strong></div>' +
      '<p class="drill-cue" aria-live="polite"></p><div class="drill-actions"><button class="pt-start" type="button"></button>' +
      '<button class="pt-finish" type="button" hidden></button></div><div class="drill-links"><button type="button" data-lesson="tab">Open lesson tab</button>' +
      '<button type="button" data-lesson="next" hidden></button></div>' +
      '<label class="drill-placement">Choose lesson<select></select></label><small class="drill-detail"></small> <a class="drill-source" target="_blank" rel="noopener"></a>';
    const find = s => panel.querySelector(s);
    const main = find('.pt-start'), secondary = find('.pt-finish'), picker = find('select'), nextButton = find('[data-lesson="next"]');
    const put = (node, text) => { if (node.textContent !== text) node.textContent = text; };
    let levels, timer, elapsed = 0, index = -1, latest, next, saving = false, alive = true;
    const active = () => timer?.songId === song.id && !!timer.drill;
    const selected = () => song.sections[song.lastSection || 0]?.name;
    function draw() {
      if (!levels || !alive) return;
      index = active() ? timer.drill.level : levels.findIndex(l => l.title === selected());
      const lesson = levels[index];
      panel.hidden = !lesson;
      if (!lesson) return;
      const plan = progress(getSessions(), index, levels.length, song.id);
      latest = plan.latest;
      const grade = !active() && latest && typeof latest.drill.steady !== 'boolean';
      const available = levels.filter(l => song.sections.some(s => s.name === l.title));
      next = available.find(l => !plan.passed.has(levels.indexOf(l)));
      put(find('header strong'), lesson.unit);
      put(find('header small'), 'Lesson ' + (index + 1) + ' of ' + levels.length);
      put(find('h3'), lesson.title);
      put(find('.drill-pattern'), lesson.pattern);
      put(find('.drill-detail'), plan.passed.size + ' of ' + levels.length + ' complete');
      const source = find('.drill-source');
      put(source, 'Read Carcassi · p. ' + lesson.sourcePage);
      source.href = 'assets/tabs/' + song.id + '.pdf#page=' + lesson.bookletPage;
      find('.drill-stage').hidden = !active();
      picker.parentElement.hidden = active();
      picker.value = lesson.title;
      nextButton.hidden = active() || grade || !next || !plan.passed.has(index);
      if (next) put(nextButton, 'Next study · ' + next.title);
      main.disabled = saving || (!active() && !grade && !!timer);
      secondary.hidden = !active() && !grade;
      secondary.disabled = saving;
      if (active()) {
        const phase = elapsed < 60 ? 0 : elapsed < 180 ? 1 : elapsed < 240 ? 2 : 3;
        const left = Math.max(0, seconds - elapsed);
        find('progress').value = elapsed;
        put(find('.drill-stage strong'), phases[phase] + ' · ' + Math.floor(left / 60) + ':' + String(left % 60).padStart(2, '0'));
        put(find('.drill-cue'), [lesson.first, lesson.fix, lesson.recall, lesson.apply][phase]);
        put(main, timer.deadline ? 'Pause lesson' : 'Resume lesson');
        put(secondary, 'Finish early');
      } else {
        put(find('.drill-cue'), grade ? lesson.check : (latest?.drill.steady === false ? 'Repeat this lesson. ' : '') + lesson.first);
        put(main, grade ? 'Played it cleanly' : timer ? 'Practice timer in use' : 'Start 6-minute lesson');
        put(secondary, 'Keep practicing');
      }
    }
    async function check(steady) {
      if (saving || !latest) return;
      saving = true; draw();
      try { await rate(latest, steady); }
      catch { notify?.('Could not save your check-in. Try again.'); }
      finally { saving = false; draw(); }
    }
    main.onclick = () => {
      if (active()) toggle();
      else if (latest && typeof latest.drill.steady !== 'boolean') check(true);
      else if (!timer && index >= 0) start(index);
    };
    secondary.onclick = () => active() ? finish() : check(false);
    picker.onchange = () => select(picker.value);
    nextButton.onclick = () => { if (next) select(next.title); };
    find('[data-lesson="tab"]').onclick = () => { select(levels[index].title); openTab(); };
    const catalog = catalogs.get(song.id) ?? fetch('assets/' + books.get(song.id) + '.json').then(r => {
      if (!r.ok) throw new Error('Course unavailable');
      return r.json();
    }).catch(e => { catalogs.delete(song.id); throw e; });
    catalogs.set(song.id, catalog);
    catalog.then(value => {
      if (!alive) return;
      levels = value;
      for (const [i, lesson] of levels.entries()) {
        if (song.sections.some(s => s.name === lesson.title)) picker.add(new Option((i + 1) + '. ' + lesson.title, lesson.title));
      }
      draw();
    }).catch(() => {
      if (alive) { panel.hidden = false; panel.textContent = 'Course could not load. Reopen the record to try again.'; }
    });
    return {
      update(current, elapsedSeconds) { timer = current; elapsed = elapsedSeconds; draw(); },
      destroy() { alive = false; }
    };
  }
  window.DailyDrills = {mount, progress, seconds, songID, isCourse: id => books.has(id)};
})();
