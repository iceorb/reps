(() => {
  'use strict';
  const seconds = 240;
  const phases = ['Try it', 'Fix one spot', 'Play from memory', 'Use it in a song'];
  let catalog;

  function dayKey(value) {
    const d = new Date(value);
    return [d.getFullYear(), String(d.getMonth() + 1).padStart(2, '0'), String(d.getDate()).padStart(2, '0')].join('-');
  }
  function progress(sessions, count, now = Date.now()) {
    const day = dayKey(now);
    const complete = sessions.filter(s => Number.isInteger(s.drill?.level) && s.drill.level >= 0 &&
      s.drill.level < count && s.seconds >= seconds && dayKey(s.endedAt) <= day);
    complete.sort((a, b) => Date.parse(a.endedAt) - Date.parse(b.endedAt) || a.id.localeCompare(b.id));
    let level = complete[0]?.drill.level ?? 0, cleanDays = 0, today, lastDay;
    for (const s of complete) {
      const date = dayKey(s.endedAt);
      if (date === lastDay) continue;
      lastDay = date;
      if (date === day) today = s;
      if (s.drill.level !== level) continue;
      cleanDays = s.drill.steady === true ? cleanDays + 1 : 0;
      if (cleanDays === 2) { level = Math.min(level + 1, count - 1); cleanDays = 0; }
    }
    return {level, cleanDays, today, canChooseStart: !complete.length};
  }
  function mount(panel, {getSessions, start, toggle, rate, notify}) {
    panel.innerHTML = '<header><strong>Daily drill</strong><small></small></header><h3></h3><p class="drill-pattern"></p>' +
      '<div class="drill-stage" hidden><progress max="240" aria-label="Daily drill progress"></progress><strong></strong></div>' +
      '<p class="drill-cue" aria-live="polite"></p><p class="drill-detail"></p><label class="drill-placement">Choose starting skill <select></select></label><div class="drill-actions">' +
      '<button class="pt-start" type="button"></button><button class="pt-finish" type="button" hidden>Needs work</button></div>';
    const find = s => panel.querySelector(s);
    let levels, timer, elapsed = 0, snapshot, lastDay, plan, saving = false, alive = true;
    let startingLevel = 0;
    const placement = find('select');
    placement.onchange = () => { startingLevel = Number(placement.value); draw(); };
    const main = find('.pt-start'), again = find('.pt-finish');
    const put = (node, text) => { if (node.textContent !== text) node.textContent = text; };
    function draw() {
      if (!levels || !alive) return;
      const sessions = getSessions(), day = dayKey(Date.now());
      if (sessions !== snapshot || day !== lastDay) {
        plan = progress(sessions, levels.length);
        snapshot = sessions; lastDay = day;
      }
      const done = plan.today, active = timer?.drill;
      const index = active?.level ?? done?.drill.level ?? (plan.canChooseStart ? startingLevel : plan.level);
      const lesson = levels[index];
      if (!lesson) return;
      panel.hidden = false;
      placement.parentElement.hidden = !!timer || !plan.canChooseStart;
      put(find('small'), '4 min · Skill ' + (index + 1) + '/' + levels.length);
      put(find('h3'), lesson.title);
      put(find('.drill-pattern'), lesson.pattern);
      find('.drill-stage').hidden = !active;
      again.hidden = !!active || !done || typeof done.drill.steady === 'boolean';
      main.hidden = !active && !!done && typeof done.drill.steady === 'boolean';
      main.disabled = saving || (!active && !done && !!timer);
      again.disabled = saving;
      let cue, detail = '';
      if (active) {
        const phase = elapsed < 30 ? 0 : elapsed < 120 ? 1 : elapsed < 180 ? 2 : 3;
        const left = Math.max(0, seconds - elapsed);
        find('progress').value = elapsed;
        put(find('.drill-stage strong'), phases[phase] + ' · ' + Math.floor(left / 60) + ':' + String(left % 60).padStart(2, '0'));
        cue = [lesson.first, lesson.fix, lesson.recall, lesson.apply][phase];
        if (phase === 3) detail = [timer.songTitle, active.section].filter(Boolean).join(' · ');
        put(main, timer.deadline ? 'Pause drill' : 'Resume drill');
      } else if (done) {
        if (!main.hidden) { cue = lesson.check; put(main, 'Two clean tries'); }
        else if (!done.drill.steady) cue = 'Logged for today. Repeat this skill next time.';
        else if (plan.level !== index) cue = 'Logged for today. Next time, ' + levels[plan.level].title.toLowerCase() + '.';
        else cue = plan.cleanDays ? 'Logged for today. 1 of 2 clean days. Try it from memory next time.' : 'Logged for today. Choose another pair of bars next time.';
      } else {
        cue = lesson.first;
        detail = plan.cleanDays ? '1 of 2 clean days. Try it from memory first.'
          : index === levels.length - 1 ? 'After two clean days, choose a new passage.' : 'Two clean days unlock the next skill.';
        put(main, timer ? 'Practice timer in use' : 'Start 4-minute drill');
      }
      put(find('.drill-cue'), cue);
      put(find('.drill-detail'), detail);
      find('.drill-detail').hidden = !detail;
    }
    async function grade(steady) {
      if (saving || !plan?.today) return;
      saving = true; draw();
      try { await rate(plan.today, steady); }
      catch { notify?.('Could not save your check-in. Try again.'); }
      finally { saving = false; draw(); }
    }
    main.onclick = () => {
      if (timer?.drill) toggle();
      else if (plan?.today) grade(true);
      else if (!timer && plan) start(plan.canChooseStart ? startingLevel : plan.level);
    };
    again.onclick = () => grade(false);
    catalog ??= fetch('assets/daily-drills.json').then(r => {
      if (!r.ok) throw new Error('Daily drill library unavailable');
      return r.json();
    }).catch(e => { catalog = undefined; throw e; });
    const rollover = setInterval(() => { if (dayKey(Date.now()) !== lastDay) draw(); }, 30000);
    catalog.then(value => {
      levels = value;
      if (!alive) return;
      for (const [i, lesson] of levels.entries()) placement.add(new Option(lesson.title, String(i)));
      draw();
    }).catch(() => {
      if (alive) { panel.hidden = false; panel.textContent = 'Daily drills could not load. Reopen Practice to try again.'; }
    });
    return {
      update(current, elapsedSeconds) { timer = current; elapsed = elapsedSeconds; draw(); },
      destroy() { alive = false; clearInterval(rollover); }
    };
  }
  window.DailyDrills = {mount, progress, seconds};
})();
